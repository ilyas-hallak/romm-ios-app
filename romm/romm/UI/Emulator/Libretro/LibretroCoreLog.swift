import Foundation
import os

/// One line written by a libretro core.
nonisolated struct CoreLogLine: Equatable, Sendable {
    /// Raw values match `retro_log_level`.
    enum Level: Int32, Comparable, Sendable {
        case debug, info, warning, error

        static func < (lhs: Level, rhs: Level) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    let level: Level
    let text: String

    /// Nil for a line without text.
    init?(level: Level, rawText: String) {
        let text = Self.shorteningPaths(in: rawText).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        self.level = Self.explainsAFrozenGame(text) ? max(level, .error) : level
        self.text = text
    }

    /// PCSX ReARMed writes these as info, but they are what a frozen game is
    /// looked up for, so they get the room of an error.
    private static func explainsAFrozenGame(_ text: String) -> Bool {
        ["libcrypt", "game crash"].contains { text.localizedCaseInsensitiveContains($0) }
    }

    fileprivate init(level: Level, text: String) {
        self.level = level
        self.text = text
    }

    /// Turns a path into `<file>.cue`, so neither folders nor game names are
    /// logged. A name without an extension stays. Names may contain spaces, so
    /// text between two paths in one line can be lost as well.
    static func shorteningPaths(in text: String) -> String {
        let character = #"(?:[^/:"'\n]|(?<=\w)'(?=\w))"#
        let folders = #"(?<=^|[\s"'<(\[=:,])/(?:\#(character)*/)+"#
        return text
            .replacingOccurrences(
                of: folders + #"\#(character)*?(\.[A-Za-z0-9]{1,4})\b"#, with: "<file>$1", options: .regularExpression
            )
            .replacingOccurrences(of: folders, with: "", options: .regularExpression)
    }
}

/// Decides which core lines reach the log. A core can write the same line on
/// every frame, and each logged line costs time while the game runs.
nonisolated struct CoreLogLimiter {
    static let window: TimeInterval = 10
    /// About half of what `LogStore` keeps, so one game cannot push out
    /// everything else. The last 100 lines are kept free for errors.
    static func maxLinesPerGame(for level: CoreLogLine.Level) -> Int {
        level == .error ? 600 : 500
    }

    /// Each level has room left once the ones below it have used theirs up.
    static func maxLines(for level: CoreLogLine.Level) -> Int {
        switch level {
        case .debug, .info: 20
        case .warning: 30
        case .error: 40
        }
    }

    private var windowStart: TimeInterval?
    private var passed = 0
    private var passedInGame = 0
    private var dropped = 0
    private var highestDroppedLevel = CoreLogLine.Level.info
    private var lastLine: CoreLogLine?
    private var repeats = 0

    /// Returns the lines to log now, which can include a summary of earlier ones.
    mutating func accept(_ line: CoreLogLine, at now: TimeInterval) -> [CoreLogLine] {
        var output: [CoreLogLine] = []
        if windowStart.map({ now - $0 >= Self.window }) ?? true {
            windowStart = now
            passed = 0
            if passedInGame < Self.maxLinesPerGame(for: .info) { output = summary() }
        }

        if line == lastLine {
            repeats += 1
        } else if passed < Self.maxLines(for: line.level), passedInGame < Self.maxLinesPerGame(for: line.level) {
            output += repeatSummary() + [line]
            lastLine = line
            passed += 1
        } else {
            dropped += 1
            highestDroppedLevel = max(highestDroppedLevel, line.level)
        }
        passedInGame += output.count
        return output
    }

    /// What was held back since the last summary.
    mutating func summary() -> [CoreLogLine] {
        var output = repeatSummary()
        if dropped > 0 {
            output.append(CoreLogLine(level: highestDroppedLevel, text: "\(dropped) more lines left out"))
            dropped = 0
            highestDroppedLevel = .info
        }
        return output
    }

    private mutating func repeatSummary() -> [CoreLogLine] {
        guard repeats > 0, let lastLine else { return [] }
        defer { repeats = 0 }
        return [CoreLogLine(level: lastLine.level, text: "repeated \(repeats) times: \(lastLine.text)")]
    }
}

/// Passes the lines of the running core on to the app log.
nonisolated enum LibretroCoreLog {
    private struct State {
        var limiter = CoreLogLimiter()
        var recordedLevels: Set<LogLevel> = []
    }

    /// Cores may log from their own threads.
    private static let state = OSAllocatedUnfairLock(initialState: State())

    /// Reads the log settings once, they are bound to the main actor.
    @MainActor static func start() {
        let recorded = Set(LogLevel.allCases.filter { LogConfiguration.shared.shouldLog($0, for: .emulator) })
        state.withLock { $0 = State(recordedLevels: recorded) }
    }

    static func receive(level: Int32, message: UnsafePointer<CChar>?) {
        guard let message,
              let line = CoreLogLine(level: .init(rawValue: level) ?? .info, rawText: String(cString: message))
        else { return }
        let now = ProcessInfo.processInfo.systemUptime
        write { $0.accept(line, at: now) }
    }

    /// Reports held back lines once the game has ended.
    static func finish() {
        write { $0.summary() }
    }

    /// The core runs on the main thread and may hang there. So this neither
    /// waits nor goes through `Logger`, or its last lines would never arrive.
    private static func write(_ next: @Sendable (inout CoreLogLimiter) -> [CoreLogLine]) {
        let entries = state.withLock { state in
            next(&state.limiter)
                .filter { state.recordedLevels.contains($0.level.logLevel) }
                .map { entry(for: $0) }
        }
        guard !entries.isEmpty else { return }
        for entry in entries {
            osLog.log(level: entry.level.rawValue >= LogLevel.warning.rawValue ? .error : .info, "\(entry.message)")
        }
        Task.detached {
            for entry in entries { await LogStore.shared.addEntry(entry) }
        }
    }

    private static let osLog = os.Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.romm.app",
        category: "Emulator"
    )

    private static func entry(for line: CoreLogLine) -> LogEntry {
        LogEntry(
            level: line.level.logLevel, category: .emulator, message: "core: \(line.text)",
            file: #fileID, function: #function, line: #line
        )
    }
}

private nonisolated extension CoreLogLine.Level {
    var logLevel: LogLevel {
        switch self {
        case .debug: .debug
        case .info: .info
        case .warning: .warning
        case .error: .error
        }
    }
}

/// Swift can only hand a plain function to C, not a method.
nonisolated func libretroCoreDidLog(level: Int32, message: UnsafePointer<CChar>?) {
    LibretroCoreLog.receive(level: level, message: message)
}
