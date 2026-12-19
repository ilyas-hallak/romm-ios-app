import Foundation

final class UserDefaultsExperimentalN64PreferenceStore: PExperimentalN64Preference {
    private let enabledKey = "emulator.n64.experimental.enabled"
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var isEnabled: Bool {
        get { userDefaults.bool(forKey: enabledKey) }
        set { userDefaults.set(newValue, forKey: enabledKey) }
    }
}
