import Foundation

final class UserDefaultsRumblePreferenceStore: PRumblePreference {
    private let enabledKey = "emulator.rumble.enabled"
    private let intensityKey = "emulator.rumble.intensity"
    private let userDefaults: UserDefaults
    /// What a fresh install reads before the player ever touches the switch.
    /// The iPhone defaults to off (rumble only plays through a connected
    /// controller or the device's own haptics, worth an explicit opt-in);
    /// tvOS defaults it on, since it only ever buzzes a controller the game
    /// actually asked for (see `TVDependencies`).
    private let defaultValue: Bool

    init(userDefaults: UserDefaults = .standard, defaultValue: Bool = false) {
        self.userDefaults = userDefaults
        self.defaultValue = defaultValue
    }

    var isEnabled: Bool {
        get { userDefaults.object(forKey: enabledKey) as? Bool ?? defaultValue }
        set { userDefaults.set(newValue, forKey: enabledKey) }
    }

    var intensity: RumbleIntensity {
        get {
            guard let raw = userDefaults.string(forKey: intensityKey),
                  let intensity = RumbleIntensity(rawValue: raw) else { return .medium }
            return intensity
        }
        set {
            userDefaults.set(newValue.rawValue, forKey: intensityKey)
        }
    }
}
