//
//  DownloadSortPreferenceStoreTests.swift
//  rommTests
//

import Testing
import Foundation
@testable import romm

struct DownloadSortPreferenceStoreTests {

    private func makeStore() -> (UserDefaultsDownloadSortPreferenceStore, UserDefaults, String) {
        let suiteName = "DownloadSortPreferenceStoreTests-\(UUID().uuidString)"
        let userDefaults = UserDefaults(suiteName: suiteName)!
        return (UserDefaultsDownloadSortPreferenceStore(userDefaults: userDefaults), userDefaults, suiteName)
    }

    @Test func getFallsBackToDownloadDateWhenUnset() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        #expect(store.get() == .downloadDate)
    }

    @Test func setThenGetRoundTrips() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        store.set(.lastPlayed)

        #expect(store.get() == .lastPlayed)
    }

    @Test func unknownStoredRawValueFallsBackToDownloadDate() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }
        userDefaults.set("Not A Real Option", forKey: "selectedDownloadSortOption")

        #expect(store.get() == .downloadDate)
    }
}
