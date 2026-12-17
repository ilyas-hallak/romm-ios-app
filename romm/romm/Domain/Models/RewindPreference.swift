import Foundation

/// User preference for PS1 rewind. Defaults to on: the pacing measurement in
/// `romm-281-messung/ergebnis.md` shows headroom in the per-frame budget, and
/// the feature costs nothing while idle, only while the player actually holds
/// the rewind combo.
protocol PRewindPreference: AnyObject {
    var isEnabled: Bool { get set }
}
