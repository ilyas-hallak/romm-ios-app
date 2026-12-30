import Foundation

final class UserDefaultsControlsHintPreferenceStore: PControlsHintPreference {
    private let key = "emulator.showsControlsHint"
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var isEnabled: Bool {
        get { userDefaults.object(forKey: key) as? Bool ?? true }
        set { userDefaults.set(newValue, forKey: key) }
    }
}
