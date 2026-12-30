import Foundation

final class UserDefaultsSpeedHotkeysPreferenceStore: PSpeedHotkeysPreference {
    private let key = "emulator.speedHotkeys"
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var current: SpeedHotkeys {
        get { userDefaults.string(forKey: key).flatMap(SpeedHotkeys.init(rawValue:)) ?? .selectTriggers }
        set { userDefaults.set(newValue.rawValue, forKey: key) }
    }
}
