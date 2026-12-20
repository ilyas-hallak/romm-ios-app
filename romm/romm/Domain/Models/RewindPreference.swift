import Foundation

/// User preference for rewind, shared across every core that supports it
/// (`LibretroCore.supportsRewind`). Defaults to on: the PS1 pacing measurement
/// in `romm-281-messung/ergebnis.md` shows headroom in the per-frame budget,
/// and the feature costs nothing while idle, only while the player actually
/// holds the rewind combo.
protocol PRewindPreference: AnyObject {
    var isEnabled: Bool { get set }
}
