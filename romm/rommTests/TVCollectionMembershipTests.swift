//
//  TVCollectionMembershipTests.swift
//  rommTests
//
//  Covers the detail screen's "Add to Collection" entry: which collections
//  it offers and how adding or removing the game updates them.
//

import Testing
import Foundation
@testable import romm

@MainActor
struct TVCollectionMembershipTests {

    private func makeMembership(repository: FakeCollectionsRepository, romId: Int = 7) -> TVCollectionMembership {
        TVCollectionMembership(
            romId: romId,
            getCollectionsUseCase: GetCollectionsUseCase(collectionsRepository: repository),
            updateCollectionUseCase: UpdateCollectionUseCase(collectionsRepository: repository)
        )
    }

    @Test func offersOnlyOwnCollectionsSortedByName() async {
        let repository = FakeCollectionsRepository()
        repository.collections = [
            .fixture(id: 1, name: "zelda", romIds: []),
            .fixture(id: 2, name: "Favorites", romIds: [], isFavorite: true),
            .fixture(id: 3, name: "Rules", romIds: [], isSmart: true),
            .fixture(id: 4, name: "Arcade", romIds: [])
        ]
        let membership = makeMembership(repository: repository)

        await membership.load()

        #expect(membership.collections.map(\.id) == [4, 1])
    }

    @Test func togglingAddsTheGameAndKeepsTheOthers() async {
        let repository = FakeCollectionsRepository()
        repository.collections = [.fixture(id: 1, name: "Couch", romIds: [3])]
        let membership = makeMembership(repository: repository)
        await membership.load()

        await membership.toggle(membership.collections[0])

        #expect(repository.updatedRomIds[1] == [3, 7])
        #expect(membership.contains(membership.collections[0]))
        #expect(membership.updatingCollectionId == nil)
    }

    @Test func togglingAgainRemovesTheGame() async {
        let repository = FakeCollectionsRepository()
        repository.collections = [.fixture(id: 1, name: "Couch", romIds: [3, 7])]
        let membership = makeMembership(repository: repository)
        await membership.load()

        await membership.toggle(membership.collections[0])

        #expect(repository.updatedRomIds[1] == [3])
        #expect(membership.contains(membership.collections[0]) == false)
    }

    @Test func aFailedUpdateKeepsTheOldStateAndReportsIt() async {
        let repository = FakeCollectionsRepository()
        repository.collections = [.fixture(id: 1, name: "Couch", romIds: [3])]
        let membership = makeMembership(repository: repository)
        await membership.load()
        repository.updateError = URLError(.notConnectedToInternet)

        await membership.toggle(membership.collections[0])

        #expect(membership.contains(membership.collections[0]) == false)
        #expect(membership.errorMessage != nil)
    }

    @Test func withoutAServerNothingIsOffered() async {
        let repository = FakeCollectionsRepository()
        repository.collectionsError = URLError(.notConnectedToInternet)
        let membership = makeMembership(repository: repository)

        await membership.load()

        #expect(membership.collections.isEmpty)
    }
}
