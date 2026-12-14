import Foundation

final class UserDefaultsTVPlatformVisibilityPreferenceStore: PTVPlatformVisibilityPreference {
    private let key = "tv.platforms.showOnlyPlayable"
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    /// Unset reads as on, so this behaves like it was always the default.
    var showOnlyPlayablePlatforms: Bool {
        get {
            guard userDefaults.object(forKey: key) != nil else { return true }
            return userDefaults.bool(forKey: key)
        }
        set { userDefaults.set(newValue, forKey: key) }
    }
}
