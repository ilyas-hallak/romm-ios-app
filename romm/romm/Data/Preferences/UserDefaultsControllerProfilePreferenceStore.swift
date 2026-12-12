import Foundation

/// Falls back to the old A/B swap switch until a profile has been picked, so
/// whoever had it on keeps the Nintendo layout.
final class UserDefaultsControllerProfilePreferenceStore: PControllerProfilePreference {
    private let key = "emulator.gamepad.controllerProfile"
    private let legacySwapKey = "emulator.gamepad.swapFaceButtons"
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var profile: ControllerProfile {
        get {
            if let raw = userDefaults.string(forKey: key), let profile = ControllerProfile(rawValue: raw) {
                return profile
            }
            return .migrated(fromSwappedFaceButtons: userDefaults.bool(forKey: legacySwapKey))
        }
        set { userDefaults.set(newValue.rawValue, forKey: key) }
    }
}
