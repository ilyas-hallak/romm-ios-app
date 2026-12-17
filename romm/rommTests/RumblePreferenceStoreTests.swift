import Foundation
import Testing
@testable import romm

struct RumblePreferenceStoreTests {
    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "test.\(UUID().uuidString)")!
    }

    @Test func offByDefault() {
        let store = UserDefaultsRumblePreferenceStore(userDefaults: makeDefaults())
        #expect(!store.isEnabled)
    }

    /// tvOS passes `defaultValue: true` (see `TVDependencies`): it only ever
    /// buzzes a controller the current game actually asked for.
    @Test func onWhenConfiguredWithADefaultOfTrue() {
        let store = UserDefaultsRumblePreferenceStore(userDefaults: makeDefaults(), defaultValue: true)
        #expect(store.isEnabled)
    }

    @Test func aStoredValueOverridesTheDefault() {
        let defaults = makeDefaults()
        UserDefaultsRumblePreferenceStore(userDefaults: defaults, defaultValue: true).isEnabled = false
        let reopened = UserDefaultsRumblePreferenceStore(userDefaults: defaults, defaultValue: true)
        #expect(!reopened.isEnabled)
    }

    @Test func persistsAcrossInstances() {
        let defaults = makeDefaults()
        UserDefaultsRumblePreferenceStore(userDefaults: defaults).isEnabled = true
        let reopened = UserDefaultsRumblePreferenceStore(userDefaults: defaults)
        #expect(reopened.isEnabled)
    }
}
