import Foundation

final class UserDefaultsAnalogSticksPreferenceStore: PAnalogSticksPreference {
    private let key = "emulator.playstation.analogSticks"
    private let userDefaults: UserDefaults
    /// What a fresh install reads before the player ever touches the switch.
    /// The iPhone defaults to the plain pad (some older titles don't get along
    /// with a DualShock); tvOS defaults it on, since every gamepad already has
    /// both sticks (see `TVDependencies`).
    private let defaultValue: Bool

    init(userDefaults: UserDefaults = .standard, defaultValue: Bool = false) {
        self.userDefaults = userDefaults
        self.defaultValue = defaultValue
    }

    var isEnabled: Bool {
        get { userDefaults.object(forKey: key) as? Bool ?? defaultValue }
        set { userDefaults.set(newValue, forKey: key) }
    }
}
