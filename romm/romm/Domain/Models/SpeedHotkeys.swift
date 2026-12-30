import Foundation

/// Which buttons, held down, rewind and fast forward a running game.
enum SpeedHotkeys: String, CaseIterable, Identifiable, Sendable {
    /// Select + L2 rewinds, Select + R2 fast forwards.
    case selectTriggers
    /// A click on the left stick rewinds, on the right one fast forwards. For
    /// PlayStation pads, whose Create/Share button also starts a tvOS recording.
    case thumbsticks

    var id: String { rawValue }

    /// What works on a pad: without stick clicks the triggers keep the job.
    func supported(hasStickClicks: Bool) -> SpeedHotkeys {
        hasStickClicks ? self : .selectTriggers
    }
}

protocol PSpeedHotkeysPreference: AnyObject {
    var current: SpeedHotkeys { get set }
}
