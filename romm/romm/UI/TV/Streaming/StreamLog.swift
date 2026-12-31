import Foundation

@MainActor
protocol PStreamLog: AnyObject {
    func append(_ line: String)
}

extension PStreamLog {
    func note(_ event: String) { append("event: \(event)") }
}

/// Keeps the numbers of the last streams in files that can be copied off the
/// device, its system log cannot. Holds nothing about the game or the server.
@MainActor
final class StreamFileLog: PStreamLog {
    private static let keptLogs = 20
    private var file: FileHandle?

    func append(_ line: String) {
        if file == nil { file = Self.makeFile() }
        try? file?.write(contentsOf: Data("\(Date.now.formatted(.iso8601)) \(line)\n".utf8))
    }

    private static func makeFile() -> FileHandle? {
        let folder = URL.cachesDirectory.appending(path: "StreamingStatistics")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let logs = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        // The names start with the time, so the oldest come first.
        logs.sorted { $0.lastPathComponent < $1.lastPathComponent }.dropLast(keptLogs - 1)
            .forEach { try? FileManager.default.removeItem(at: $0) }
        let url = folder.appending(path: "\(Int(Date.now.timeIntervalSince1970)).log")
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else { return nil }
        return try? FileHandle(forWritingTo: url)
    }
}

#if REMOTE_LOGS
/// Hands every line to the app's log, which test builds send to the log server.
/// Always on there, nobody turns on a log before something goes wrong.
@MainActor
final class StreamRemoteLog: PStreamLog {
    private let file: PStreamLog?

    init(file: PStreamLog?) {
        self.file = file
    }

    func append(_ line: String) {
        Logger.emulator.info("stream: \(line)")
        file?.append(line)
    }
}
#endif

extension StreamStatistics {
    /// For the player, `logLine` has everything.
    var summary: String {
        let network = roundTripMilliseconds.map { String(format: "%.0f ms", $0) } ?? "unknown"
        let server = serverFramesPerSecond.map { String(format: "%.0f", $0) } ?? "unknown"
        return [
            "Pictures per second: \(shownFramesPerSecond) shown, \(server) from the server, \(unchangedFrames) without a change",
            "Controller: \(inputs) inputs per second",
            "Network: \(network) there and back",
            String(format: "Hiccups: %d late, longest wait %.0f ms, %d lost", lateFrames, longestGapMilliseconds, droppedFrames),
            String(format: "Data: %.1f Mbit/s at %dx%d", megabitsPerSecond, width, height),
        ].joined(separator: "\n")
    }

    var logLine: String {
        let numbers = String(
            format: "%dx%d, %d fps, unchanged %d, inputs %d, late %d, longest gap %.0f ms, dropped %d, round trip %.0f ms, audio buffer %.0f ms, "
                + "decode %.1f ms, %.1f Mbit/s, longest decode %.0f ms, longest ack gap %.0f ms, longest handling %.1f ms, "
                + "decoder queue %d, key frames %d, largest frame %.0f kB",
            width, height, shownFramesPerSecond, unchangedFrames, inputs, lateFrames, longestGapMilliseconds, droppedFrames, roundTripMilliseconds ?? -1,
            audioQueueMilliseconds, decodeMilliseconds, megabitsPerSecond, longestDecodeMilliseconds,
            longestAcknowledgeGapMilliseconds, longestHandlingMilliseconds, decoderQueue, keyFrames,
            Double(largestFrameBytes) / 1000
        )
        guard let serverFramesPerSecond, let serverEncodeMilliseconds else { return numbers }
        return numbers + String(
            format: ", server %.0f fps, encode %.1f ms, pipeline %.1f ms",
            serverFramesPerSecond, serverEncodeMilliseconds, serverPipelineMilliseconds ?? -1
        )
    }
}
