//
//  TVFavoriteStatusStoreTests.swift
//  rommTests
//

import Testing
@testable import romm

@MainActor
struct TVFavoriteStatusStoreTests {

    @Test func fallsBackToTheServerValueWithoutAnOverride() {
        let store = TVFavoriteStatusStore()

        #expect(store.isFavourite(1, serverValue: true) == true)
        #expect(store.isFavourite(1, serverValue: false) == false)
    }

    @Test func anOverrideWinsOverTheServerValue() {
        let store = TVFavoriteStatusStore()

        store.setFavourite(1, isFavourite: true)

        #expect(store.isFavourite(1, serverValue: false) == true)
    }

    @Test func overridesAreTrackedPerRom() {
        let store = TVFavoriteStatusStore()

        store.setFavourite(1, isFavourite: true)

        #expect(store.isFavourite(2, serverValue: false) == false)
    }
}
