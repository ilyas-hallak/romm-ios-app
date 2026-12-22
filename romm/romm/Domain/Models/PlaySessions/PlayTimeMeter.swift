import Foundation

/// Adds up the time a game was really running.
///
/// Measured with a clock that ignores changes of the system time, so a session
/// can never end before it started.
nonisolated struct PlayTimeMeter {
    struct Reading: Equatable {
        let startTime: Date
        /// The last moment the game was running, not the moment of quitting.
        let endTime: Date
        let durationMs: Int
    }

    private var start: (date: Date, instant: ContinuousClock.Instant)?
    private var runningSince: ContinuousClock.Instant?
    private var lastRunning: ContinuousClock.Instant?
    private var active: Duration = .zero

    mutating func run(at instant: ContinuousClock.Instant, date: Date) {
        guard runningSince == nil else { return }
        if start == nil { start = (date, instant) }
        runningSince = instant
    }

    mutating func halt(at instant: ContinuousClock.Instant) {
        guard let runningSince else { return }
        active += instant - runningSince
        lastRunning = instant
        self.runningSince = nil
    }

    /// Nil below one second of play. The server works in whole seconds and
    /// refuses a session that ends in the second it started.
    func reading(at instant: ContinuousClock.Instant) -> Reading? {
        guard let start, let end = runningSince == nil ? lastRunning : instant else { return nil }
        let total = active + (runningSince.map { instant - $0 } ?? .zero)
        guard total >= .seconds(1) else { return nil }
        return Reading(
            startTime: Date(timeIntervalSince1970: start.date.timeIntervalSince1970.rounded(.down)),
            endTime: start.date.addingTimeInterval((end - start.instant) / .seconds(1)),
            durationMs: Int(total / .milliseconds(1))
        )
    }
}
