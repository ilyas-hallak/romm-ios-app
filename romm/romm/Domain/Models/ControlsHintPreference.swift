import Foundation

/// Whether a game shows for a moment which buttons do what when it starts.
protocol PControlsHintPreference: AnyObject {
    var isEnabled: Bool { get set }
}
