import Foundation

final class UserDefaultsPALFrameRateHintPreferenceStore: PPALFrameRateHintPreference {
    private let key = "tv.palFrameRateHint.dismissed"
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var hasDismissedHint: Bool {
        get { userDefaults.bool(forKey: key) }
        set { userDefaults.set(newValue, forKey: key) }
    }
}
