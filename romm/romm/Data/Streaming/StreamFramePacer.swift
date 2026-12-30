import Foundation

/// Decides when to show a picture. Pictures arrive unevenly, shown at once
/// that is visible as stutter. This holds each one back a little and spaces
/// them by the rate they arrive at on average. It holds them back longer after
/// one came too late, and slowly less again while they come in time.
///
/// The server only sends changed pictures, so a gap alone can also be a slow
/// scene. It was late when the ones behind it then arrive faster than any
/// scene runs.
///
/// All times are seconds on one steady clock.
nonisolated struct StreamFramePacer {
    /// How far a picture is held back, the most unevenness that stays hidden.
    private(set) var delay: Double
    private let shortestDelay: Double
    private let longestDelay: Double

    /// Longer than this is a pause, not the rate of the stream.
    private static let longestInterval = 0.25
    private static let shortestInterval = 1.0 / 60
    private static let intervalWeight = 0.02
    /// Enough that a burst after a hiccup is no faster stream yet.
    private static let recentGapCount = 12
    private static let correctionWeight = 0.05
    /// Seconds of delay given back per second.
    private static let recovery = 0.001

    private var interval = shortestInterval
    /// How late the last late picture was, as far as not made up for yet.
    private var lateness = 0.0
    private var recentGaps: [Double] = []
    private var lastArrival: Double?
    private var lastShown: Double?

    init(delay: Double, longestDelay: Double) {
        self.delay = delay
        shortestDelay = delay
        self.longestDelay = longestDelay
    }

    mutating func showTime(arrival: Double) -> Double {
        defer { lastArrival = arrival }
        guard let lastArrival, let lastShown, arrival - lastArrival < Self.longestInterval else {
            let start = arrival + delay
            lastShown = start
            lateness = 0
            recentGaps = []
            return start
        }
        let gap = arrival - lastArrival
        if let faster = fasterInterval(after: gap) {
            interval = faster
            lateness = 0
            let start = max(arrival + delay, lastShown)
            self.lastShown = start
            return start
        }
        interval += (gap - interval) * Self.intervalWeight
        let next = lastShown + interval
        delay = max(delay - gap * Self.recovery, shortestDelay)
        if arrival > next {
            lateness = arrival - next
        } else {
            let madeUp = min(max(Self.shortestInterval - gap, 0), lateness)
            delay = min(delay + madeUp, longestDelay)
            lateness = madeUp > 0 ? lateness - madeUp : 0
        }
        let target = arrival + delay
        // Slowly back to the wanted delay, never into the past and never into a growing queue.
        let time = min(max(next + (target - next) * Self.correctionWeight, arrival), arrival + longestDelay)
        self.lastShown = time
        return time
    }

    /// Set once when a slow scene is over. The average would take seconds to
    /// follow, and hold the pictures back too long until then.
    private mutating func fasterInterval(after gap: Double) -> Double? {
        recentGaps.append(gap)
        if recentGaps.count > Self.recentGapCount { recentGaps.removeFirst() }
        guard recentGaps.count == Self.recentGapCount else { return nil }
        let recent = max(recentGaps.reduce(0, +) / Double(recentGaps.count), Self.shortestInterval)
        return recent < interval * 0.6 ? recent : nil
    }
}
