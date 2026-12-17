import Foundation

final class UserDefaultsRewindPreferenceStore: PRewindPreference {
    private let enabledKey = "emulator.rewind.enabled"
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var isEnabled: Bool {
        get { userDefaults.object(forKey: enabledKey) as? Bool ?? true }
        set { userDefaults.set(newValue, forKey: enabledKey) }
    }
}
