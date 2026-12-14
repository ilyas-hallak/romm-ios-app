//
//  UserDefaultsTVPlatformVisibilityPreferenceStoreTests.swift
//  rommTests
//

import Testing
import Foundation
@testable import romm

struct UserDefaultsTVPlatformVisibilityPreferenceStoreTests {

    private func makeStore() -> (UserDefaultsTVPlatformVisibilityPreferenceStore, UserDefaults, String) {
        let suiteName = "TVPlatformVisibilityPreferenceStoreTests-\(UUID().uuidString)"
        let userDefaults = UserDefaults(suiteName: suiteName)!
        return (UserDefaultsTVPlatformVisibilityPreferenceStore(userDefaults: userDefaults), userDefaults, suiteName)
    }

    @Test func defaultsToOnWhenNeverSet() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        #expect(store.showOnlyPlayablePlatforms == true)
    }

    @Test func setThenGetRoundTrips() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        store.showOnlyPlayablePlatforms = false

        #expect(store.showOnlyPlayablePlatforms == false)
    }
}
