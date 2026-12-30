import AVFoundation
import os

/// Decodes the Opus packets and plays them. Call it from one queue only.
nonisolated final class StreamAudioPlayer: @unchecked Sendable {
    /// More than this waiting means the clocks drifted apart or the network
    /// stalled. What waits is dropped then, so sound stays close to the picture.
    private static let maximumQueuedSeconds = 0.12
    private static let sampleRate = 48_000.0

    private struct Queue {
        var frames = 0
        /// Dropped buffers report back late, they no longer count then.
        var generation = 0
    }

    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let output = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)
    private var converter: AVAudioConverter?
    private var framesPerPacket = 0
    private let queue = OSAllocatedUnfairLock(initialState: Queue())
    private static let restartInterval = Duration.seconds(1)
    private var lastStart: ContinuousClock.Instant?
    private var isStopped = false

    var queuedSeconds: Double { Double(queue.withLock { $0.frames }) / Self.sampleRate }

    init() {
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: output)
    }

    func start() {
        guard !isStopped else { return }
        lastStart = .now
        dropQueue()
        do {
            #if !os(macOS)
            try AVAudioSession.sharedInstance().setCategory(.playback)
            try AVAudioSession.sharedInstance().setActive(true)
            #endif
            try engine.start()
        } catch {
            // A call can hold the output, `play` tries again.
            return
        }
        playNode()
    }

    /// Playing on a stopped engine would crash, and the system can stop it at
    /// any time, so this asks right before.
    private func playNode() {
        if engine.isRunning { node.play() }
    }

    /// For good. Leaves the audio session active, because a reconnect may use
    /// it already. The screen that shows the stream gives it back.
    func stop() {
        isStopped = true
        node.stop()
        engine.stop()
    }

    func play(_ packet: Data) {
        // The system stops the engine when the output changes, for example to AirPods.
        if !engine.isRunning, lastStart.map({ .now - $0 >= Self.restartInterval }) ?? true { start() }
        guard !isStopped, engine.isRunning, let buffer = decode(packet) else { return }
        if queuedSeconds >= Self.maximumQueuedSeconds {
            dropQueue()
            playNode()
        }
        let frames = Int(buffer.frameLength)
        let generation = queue.withLock {
            $0.frames += frames
            return $0.generation
        }
        node.scheduleBuffer(buffer) { [queue] in
            queue.withLock { if $0.generation == generation { $0.frames -= frames } }
        }
    }

    private func dropQueue() {
        node.stop()
        queue.withLock { $0 = Queue(generation: $0.generation + 1) }
    }

    func decode(_ packet: Data) -> AVAudioPCMBuffer? {
        guard let frames = Self.frameCount(of: packet), let output else { return nil }
        if converter == nil || frames != framesPerPacket {
            converter = Self.makeConverter(framesPerPacket: frames, output: output)
            framesPerPacket = frames
        }
        guard let converter, let pcm = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: AVAudioFrameCount(frames)) else { return nil }

        let compressed = AVAudioCompressedBuffer(format: converter.inputFormat, packetCapacity: 1, maximumPacketSize: packet.count)
        packet.withUnsafeBytes { bytes in
            if let base = bytes.baseAddress { compressed.data.copyMemory(from: base, byteCount: packet.count) }
        }
        compressed.packetCount = 1
        compressed.byteLength = UInt32(packet.count)
        compressed.packetDescriptions?.pointee = AudioStreamPacketDescription(
            mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(packet.count)
        )

        var isConsumed = false
        var error: NSError?
        converter.convert(to: pcm, error: &error) { _, status in
            status.pointee = isConsumed ? .noDataNow : .haveData
            defer { isConsumed = true }
            return isConsumed ? nil : compressed
        }
        return error == nil && pcm.frameLength > 0 ? pcm : nil
    }

    private static func makeConverter(framesPerPacket: Int, output: AVAudioFormat) -> AVAudioConverter? {
        var description = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0,
            mFramesPerPacket: UInt32(framesPerPacket), mBytesPerFrame: 0, mChannelsPerFrame: 2, mBitsPerChannel: 0, mReserved: 0
        )
        return AVAudioFormat(streamDescription: &description).flatMap { AVAudioConverter(from: $0, to: output) }
    }

    /// Samples per channel at 48 kHz, read from the packet's first byte (RFC 6716, 3.1).
    static func frameCount(of packet: Data) -> Int? {
        guard let toc = packet.first else { return nil }
        let configuration = Int(toc >> 3)
        let frameSize = switch configuration {
        case 0..<12: [480, 960, 1920, 2880][configuration % 4]
        case 12..<16: [480, 960][configuration % 2]
        default: [120, 240, 480, 960][configuration % 4]
        }
        switch toc & 3 {
        case 0: return frameSize
        case 1, 2: return frameSize * 2
        default:
            guard packet.count > 1 else { return nil }
            return frameSize * Int(packet[packet.startIndex + 1] & 0x3F)
        }
    }
}
