//
//  TVGameActionTests.swift
//  rommTests
//
//  Covers TVGameAction.available(): which actions apply to a game, shared by
//  the detail screen's "…" menu and the Downloads tab's context menu.
//

import Testing
@testable import romm

struct TVGameActionTests {

    @Test func alwaysOffersToggleFavourite() {
        let actions = TVGameAction.available(isFavourite: false, canDelete: false)

        #expect(actions.contains { $0.id == "toggleFavourite" })
    }

    @Test func offersDeleteOnlyWhenTheGameCanBeDeleted() {
        let withoutDelete = TVGameAction.available(isFavourite: false, canDelete: false)
        let withDelete = TVGameAction.available(isFavourite: false, canDelete: true)

        #expect(!withoutDelete.contains { $0.id == "delete" })
        #expect(withDelete.contains { $0.id == "delete" })
    }

    @Test func carriesTheFavouriteStatusItWasGiven() {
        let actions = TVGameAction.available(isFavourite: true, canDelete: false)

        guard case .toggleFavourite(let isFavourite) = actions.first else {
            Issue.record("expected the first action to be toggleFavourite")
            return
        }
        #expect(isFavourite)
    }

    @Test func omitsToggleFavouriteWhenAskedTo() {
        let actions = TVGameAction.available(isFavourite: true, canDelete: true, includeFavourite: false)

        #expect(!actions.contains { $0.id == "toggleFavourite" })
        #expect(actions.contains { $0.id == "delete" })
    }

    @Test func isEmptyWithoutFavouriteAndWithoutDelete() {
        let actions = TVGameAction.available(isFavourite: false, canDelete: false, includeFavourite: false)

        #expect(actions.isEmpty)
    }
}
