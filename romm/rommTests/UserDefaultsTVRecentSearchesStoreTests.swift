//
//  UserDefaultsTVRecentSearchesStoreTests.swift
//  rommTests
//

import Testing
import Foundation
@testable import romm

struct UserDefaultsTVRecentSearchesStoreTests {

    private func makeStore() -> (UserDefaultsTVRecentSearchesStore, UserDefaults, String) {
        let suiteName = "TVRecentSearchesStoreTests-\(UUID().uuidString)"
        let userDefaults = UserDefaults(suiteName: suiteName)!
        return (UserDefaultsTVRecentSearchesStore(userDefaults: userDefaults), userDefaults, suiteName)
    }

    @Test func emptyWhenNothingRecordedYet() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        #expect(store.recentTerms.isEmpty)
    }

    @Test func recordAddsTheTermAtTheFront() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        store.record("mario")
        store.record("zelda")

        #expect(store.recentTerms == ["zelda", "mario"])
    }

    @Test func recordingAnExistingTermMovesItToTheFrontInsteadOfDuplicating() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        store.record("mario")
        store.record("zelda")
        store.record("Mario")

        #expect(store.recentTerms == ["Mario", "zelda"])
    }

    @Test func recordIgnoresBlankTerms() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        store.record("   ")

        #expect(store.recentTerms.isEmpty)
    }

    @Test func recordKeepsOnlyTheNewestEightTerms() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        for i in 0..<10 {
            store.record("term\(i)")
        }

        #expect(store.recentTerms.count == 8)
        #expect(store.recentTerms.first == "term9")
        #expect(!store.recentTerms.contains("term0"))
        #expect(!store.recentTerms.contains("term1"))
    }

    @Test func clearRemovesEveryTerm() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        store.record("mario")
        store.clear()

        #expect(store.recentTerms.isEmpty)
    }
}
