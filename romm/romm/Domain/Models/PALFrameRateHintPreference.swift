import Foundation

/// Whether the user has dismissed the one-time hint to turn on tvOS's "Match
/// Frame Rate" setting for PAL games. tvOS only: there is no such system
/// setting on iOS.
protocol PPALFrameRateHintPreference: AnyObject {
    var hasDismissedHint: Bool { get set }
}
