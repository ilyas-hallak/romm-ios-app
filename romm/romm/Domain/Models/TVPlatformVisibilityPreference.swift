import Foundation

/// Whether platforms without a tvOS core are hidden across the Apple TV app.
/// Stored globally, defaults to on: a game that cannot start is the least
/// comfortable thing the app can show. Class-bound so a view can set
/// `showOnlyPlayablePlatforms` through a `let` reference, the same as
/// `PControllerProfilePreference`.
protocol PTVPlatformVisibilityPreference: AnyObject {
    var showOnlyPlayablePlatforms: Bool { get set }
}
