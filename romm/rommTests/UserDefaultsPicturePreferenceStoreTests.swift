import Testing
import Foundation
@testable import romm

struct UserDefaultsPicturePreferenceStoreTests {

    private func makeStore() -> (UserDefaultsPicturePreferenceStore, UserDefaults, String) {
        let suiteName = "PicturePreferenceStoreTests-\(UUID().uuidString)"
        let userDefaults = UserDefaults(suiteName: suiteName)!
        return (UserDefaultsPicturePreferenceStore(userDefaults: userDefaults), userDefaults, suiteName)
    }

    @Test func defaultsToSharp() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        #expect(store.mode(forRomId: 1) == .sharp)
    }

    @Test func setThenGetRoundTrips() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        store.setMode(.classic, forRomId: 1)

        #expect(store.mode(forRomId: 1) == .classic)
    }

    @Test func keepsEachROMIndependent() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        store.setMode(.classic, forRomId: 1)

        #expect(store.mode(forRomId: 2) == .sharp)
    }

    @Test func ignoresAnUnknownStoredValue() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        userDefaults.set(["1": "pixelPerfect"], forKey: "libretro.pictureMode")

        #expect(store.mode(forRomId: 1) == .sharp)
    }
}
