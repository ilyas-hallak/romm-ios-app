import Foundation

/// Whether the Apple TV offers N64 games. Off by default while the core is
/// experimental, N64 then shows up as not playable like before.
protocol PExperimentalN64Preference: AnyObject {
    var isEnabled: Bool { get set }
}
