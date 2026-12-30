import CoreMedia
import Foundation

/// Runs one connection to a stream: decodes picture and sound and passes the
/// controller on. A reconnect takes a new instance.
nonisolated final class StreamPlayer: PStreamPlayer, @unchecked Sendable {
    let id = UUID()

    private struct Counters {
        var received = 0
        var unchanged = 0
        var inputs = 0
        var bytes = 0
        var shown = 0
        var decodeTime = Duration.zero
        var longestGap = Duration.zero
        var lateFrames = 0
        var longestDecode = Duration.zero
        var longestHandling = Duration.zero
        var decoding = 0
        var longestAcknowledgeGap = Duration.zero
        var statistics = StreamStatistics()
    }

    private static let keyFrameReminder = Duration.seconds(2)
    /// An encoder says "same as before" in far less, a changed one takes more.
    private static let unchangedFrameBytes = 400

    private let connection: SelkiesConnection
    private let decoder: StreamVideoDecoder
    private let audio: StreamAudioPlayer?
    /// Starting the audio output can block for a while, which must not hold up the picture.
    private let audioQueue = DispatchQueue(label: "romm.streaming.audio", qos: .userInteractive)
    private let lock = NSLock()
    private var counters = Counters()
    private var lastFrameId: UInt16?
    private var lastArrival: ContinuousClock.Instant?
    /// One and a half frames.
    private let lateGap: Duration
    private let pictureTimeout: Duration
    /// How long the server's pictures have not made it to the screen. Nil while
    /// none is due, a still picture is not sent again.
    private var waitForPicture: Duration?

    /// - Parameters:
    ///   - greetingTimeout: How long the server may take to answer at all.
    ///   - pictureTimeout: How long the picture may stay away. The server can
    ///     send a format the app does not know, which would stay black or
    ///     frozen forever.
    ///   - onPicture: Called on a decoder thread.
    ///   - onEvent: Called on the connection's queue.
    init(
        endpoint: SelkiesEndpoint,
        settings: SelkiesStreamSettings,
        playsAudio: Bool,
        trustPolicy: PServerTrustPolicy = ServerTrustPolicy(),
        greetingTimeout: Duration = .seconds(15),
        pictureTimeout: Duration = .seconds(8),
        onPicture: @escaping @Sendable (CMSampleBuffer) -> Void,
        onEvent: @escaping @Sendable (StreamPlayerEvent) -> Void
    ) {
        connection = SelkiesConnection(
            endpoint: endpoint, settings: settings, wantsAudio: playsAudio, trustPolicy: trustPolicy,
            greetingTimeout: greetingTimeout
        )
        decoder = StreamVideoDecoder(queue: connection.queue)
        self.pictureTimeout = pictureTimeout
        lateGap = .seconds(1.5 / Double(settings.framesPerSecond))
        audio = playsAudio ? StreamAudioPlayer() : nil

        decoder.onPicture = { [weak self] picture, duration in
            self?.pictureWasShown()
            self?.count {
                $0.decoding = max(0, $0.decoding - 1)
                $0.shown += 1
                $0.decodeTime += duration
                $0.longestDecode = max($0.longestDecode, duration)
            }
            onPicture(picture)
        }
        decoder.onNeedsKeyFrame = { [weak self, connection] in
            self?.expectPicture()
            self?.count {
                $0.decoding = 0
                $0.statistics.droppedFrames += 1
            }
            connection.requestKeyFrame()
        }
        connection.onVideo = { [weak self] frame in
            let started = ContinuousClock.now
            self?.countArrival(of: frame)
            self?.decoder.decode(frame)
            self?.count { $0.longestHandling = max($0.longestHandling, .now - started) }
        }
        connection.onPictureMessage = { [weak self] in self?.expectPicture() }
        connection.onTick = { [weak self] in self?.checkForPicture() }
        connection.onAudio = { [weak self] packet in
            self?.audioQueue.async { self?.audio?.play(packet) }
        }
        connection.onReset = { [weak self] in
            self?.lastFrameId = nil
            self?.decoder.reset()
            self?.expectPicture()
        }
        connection.onRoundTrip = { [weak self] duration in
            self?.count { $0.statistics.roundTripMilliseconds = duration / .milliseconds(1) }
        }
        connection.onAcknowledge = { [weak self] gap in
            self?.count { $0.longestAcknowledgeGap = max($0.longestAcknowledgeGap, gap) }
        }
        connection.onStatistics = { [weak self] server in
            self?.count {
                $0.statistics.serverFramesPerSecond = server.encoded_fps
                $0.statistics.serverEncodeMilliseconds = server.encode_ms
                $0.statistics.serverPipelineMilliseconds = server.pipeline_ms
            }
        }
        connection.onEvent = { [weak self, id] kind in
            if case .connected = kind { self?.expectPicture() }
            onEvent(StreamPlayerEvent(playerID: id, kind: kind))
        }
    }

    func start() {
        audioQueue.async { self.audio?.start() }
        connection.start()
    }

    func stop() {
        connection.close(.requested)
        connection.queue.async { self.decoder.reset() }
        audioQueue.async { self.audio?.stop() }
    }

    /// The server gives the session's owner the first slot.
    func send(_ message: StreamPadMessage) {
        connection.send(.pad(message, slot: 0))
        switch message {
        case .button, .axis: count { $0.inputs += 1 }
        case .connected, .disconnected, .heartbeat: break
        }
    }

    private func expectPicture() {
        lock.withLock { if waitForPicture == nil { waitForPicture = .zero } }
    }

    private func pictureWasShown() {
        lock.withLock { waitForPicture = nil }
    }

    /// Counted in ticks, so time in the background does not end the stream.
    private func checkForPicture() {
        guard let wait = lock.withLock({
            waitForPicture = waitForPicture.map { $0 + SelkiesConnection.tickInterval }
            return waitForPicture
        }) else { return }
        if wait > pictureTimeout { return connection.close(.noPicture) }
        // The server may have ignored the first request, and on a still picture
        // no frame comes that would ask again.
        let reminders = (wait - SelkiesConnection.tickInterval) / Self.keyFrameReminder
        if Int(wait / Self.keyFrameReminder) > Int(reminders) { connection.requestKeyFrame() }
    }

    /// Call once a second, every call starts a new window.
    func takeStatistics() -> StreamStatistics {
        lock.withLock {
            var result = counters.statistics
            result.receivedFramesPerSecond = counters.received
            result.shownFramesPerSecond = counters.shown
            result.unchangedFrames = counters.unchanged
            result.inputs = counters.inputs
            result.longestGapMilliseconds = counters.longestGap / .milliseconds(1)
            result.lateFrames = counters.lateFrames
            result.longestHandlingMilliseconds = counters.longestHandling / .milliseconds(1)
            result.longestDecodeMilliseconds = counters.longestDecode / .milliseconds(1)
            result.longestAcknowledgeGapMilliseconds = counters.longestAcknowledgeGap / .milliseconds(1)
            result.megabitsPerSecond = Double(counters.bytes) * 8 / 1_000_000
            if counters.shown > 0 {
                result.decodeMilliseconds = counters.decodeTime / .milliseconds(1) / Double(counters.shown)
            }
            result.audioQueueMilliseconds = (audio?.queuedSeconds ?? 0) * 1000
            let decoding = counters.decoding
            counters = Counters(statistics: counters.statistics)
            counters.decoding = decoding
            counters.statistics.decoderQueue = decoding
            counters.statistics.keyFrames = 0
            counters.statistics.largestFrameBytes = 0
            return result
        }
    }

    private func countArrival(of frame: SelkiesVideoFrame) {
        let missing = lastFrameId.map { Int(frame.id &- $0 &- 1) } ?? 0
        lastFrameId = frame.id
        let now = ContinuousClock.now
        let gap = lastArrival.map { now - $0 } ?? .zero
        lastArrival = now
        count {
            $0.longestGap = max($0.longestGap, gap)
            if gap > lateGap { $0.lateFrames += 1 }
            $0.received += 1
            if frame.payload.count < Self.unchangedFrameBytes { $0.unchanged += 1 }
            $0.bytes += frame.payload.count
            $0.decoding += 1
            $0.statistics.decoderQueue = max($0.statistics.decoderQueue, $0.decoding)
            $0.statistics.keyFrames += frame.isKeyFrame ? 1 : 0
            $0.statistics.largestFrameBytes = max($0.statistics.largestFrameBytes, frame.payload.count)
            $0.statistics.width = frame.width
            $0.statistics.height = frame.height
            // A larger jump means the numbering started over.
            if missing < 1000 { $0.statistics.droppedFrames += missing }
        }
    }

    private func count(_ change: (inout Counters) -> Void) {
        lock.withLock { change(&counters) }
    }
}
