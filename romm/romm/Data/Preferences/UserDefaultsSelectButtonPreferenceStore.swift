import Foundation

final class UserDefaultsSelectButtonPreferenceStore: PSelectButtonPreference {
    private let key = "emulator.selectButton"
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var chosen: SelectButton? {
        get { userDefaults.string(forKey: key).flatMap(SelectButton.init(rawValue:)) }
        set { userDefaults.set(newValue?.rawValue, forKey: key) }
    }
}
