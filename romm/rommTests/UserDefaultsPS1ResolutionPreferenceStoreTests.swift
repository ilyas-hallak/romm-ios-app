import Testing
import Foundation
@testable import romm

struct UserDefaultsPS1ResolutionPreferenceStoreTests {

    private func makeStore() -> (UserDefaultsPS1ResolutionPreferenceStore, UserDefaults, String) {
        let suiteName = "PS1ResolutionPreferenceStoreTests-\(UUID().uuidString)"
        let userDefaults = UserDefaults(suiteName: suiteName)!
        return (UserDefaultsPS1ResolutionPreferenceStore(userDefaults: userDefaults), userDefaults, suiteName)
    }

    @Test func defaultsToNotEnhanced() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        #expect(store.isEnhanced(forRomId: 1) == false)
    }

    @Test func setThenGetRoundTrips() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        store.setEnhanced(true, forRomId: 1)

        #expect(store.isEnhanced(forRomId: 1) == true)
    }

    @Test func keepsEachROMIndependent() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        store.setEnhanced(true, forRomId: 1)

        #expect(store.isEnhanced(forRomId: 2) == false)
    }
}
