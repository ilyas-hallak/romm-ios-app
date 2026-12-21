//
//  TVCollectionsViewModelTests.swift
//  rommTests
//
//  Covers how the Collections side of the Library tab turns the server's
//  collections into shelves, and how it copes with a failing request.
//

import Testing
import Foundation
@testable import romm

@MainActor
struct TVCollectionsViewModelTests {

    private let resolver = CoverURLResolver(serverURL: "https://romm.example")

    @Test func ownCollectionsComeFirstWithFavouritesOnTop() {
        let sections = TVCollectionsViewModel.sections(
            collections: [
                Collection.fixture(id: 1, name: "Zelda Marathon", romIds: [1]),
                Collection.fixture(id: 2, name: "Favorites", romIds: [2], isFavorite: true),
                Collection.fixture(id: 3, name: "Arcade Night", romIds: [3])
            ],
            smartCollections: [Collection.fixture(id: 1, name: "Unplayed", romIds: [4], isSmart: true)],
            downloadedRomIds: [],
            resolver: resolver
        )

        #expect(sections.map(\.title) == ["Your Collections", "Smart Collections"])
        #expect(sections.first?.rows.map(\.name) == ["Favorites", "Arcade Night", "Zelda Marathon"])
    }

    @Test func emptyCollectionsAndEmptySectionsAreLeftOut() {
        let sections = TVCollectionsViewModel.sections(
            collections: [Collection.fixture(id: 1, name: "Empty", romIds: [])],
            smartCollections: [],
            downloadedRomIds: [],
            resolver: resolver
        )

        #expect(sections.isEmpty)
    }

    @Test func smartAndOwnCollectionWithTheSameIdStayApart() {
        let sections = TVCollectionsViewModel.sections(
            collections: [Collection.fixture(id: 7, name: "Own", romIds: [1])],
            smartCollections: [Collection.fixture(id: 7, name: "Smart", romIds: [1], isSmart: true)],
            downloadedRomIds: [],
            resolver: resolver
        )

        let ids = sections.flatMap(\.rows).map(\.id)
        #expect(Set(ids).count == 2)
    }

    @Test func rowCountsGamesOnThisAppleTVAndResolvesCovers() {
        let sections = TVCollectionsViewModel.sections(
            collections: [
                Collection.fixture(
                    id: 1,
                    name: "Mixed",
                    romIds: [1, 2, 3],
                    covers: ["/assets/a.png", "/assets/b.png", "/assets/c.png", "/assets/d.png"]
                )
            ],
            smartCollections: [],
            downloadedRomIds: [2, 3, 99],
            resolver: resolver
        )

        let row = sections.first?.rows.first
        #expect(row?.downloadedCount == 2)
        #expect(row?.coverURLs.count == TVCollectionRow.mosaicSize)
        #expect(row?.coverURLs.first?.absoluteString == "https://romm.example/assets/a.png")
    }

    @Test func loadKeepsOwnCollectionsWhenSmartCollectionsFail() async {
        let repository = FakeCollectionsRepository()
        repository.collections = [Collection.fixture(id: 1, name: "Couch", romIds: [1])]
        repository.smartError = URLError(.badServerResponse)
        let viewModel = makeViewModel(repository: repository)

        await viewModel.load()

        #expect(viewModel.sections.map(\.title) == ["Your Collections"])
        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.isLoading == false)
    }

    @Test func loadReportsAnErrorWhenCollectionsFail() async {
        let repository = FakeCollectionsRepository()
        repository.collectionsError = URLError(.notConnectedToInternet)
        let viewModel = makeViewModel(repository: repository)

        await viewModel.load()

        #expect(viewModel.sections.isEmpty)
        #expect(viewModel.errorMessage != nil)
        #expect(viewModel.isLoading == false)
    }

    @Test func loadCachesWhatTheServerReturned() async {
        let repository = FakeCollectionsRepository()
        repository.collections = [.fixture(id: 1, name: "Couch", romIds: [1])]
        repository.smartCollections = [.fixture(id: 2, name: "Unplayed", romIds: [2], isSmart: true)]
        let cache = InMemoryCollectionsCache()
        let viewModel = makeViewModel(repository: repository, cache: cache)

        await viewModel.load()

        #expect(cache.storedSnapshot?.collections.map(\.id) == [1])
        #expect(cache.storedSnapshot?.smartCollections.map(\.id) == [2])
        #expect(viewModel.isOffline == false)
    }

    @Test func loadShowsTheCacheWhenTheServerIsNotReachable() async {
        let repository = FakeCollectionsRepository()
        repository.collectionsError = URLError(.notConnectedToInternet)
        let cache = InMemoryCollectionsCache()
        cache.storedSnapshot = CollectionsSnapshot(
            collections: [.fixture(id: 1, name: "Couch", romIds: [1])],
            smartCollections: []
        )
        let viewModel = makeViewModel(repository: repository, cache: cache)

        await viewModel.load()

        #expect(viewModel.sections.flatMap(\.rows).map(\.name) == ["Couch"])
        #expect(viewModel.isOffline)
        #expect(viewModel.errorMessage == nil)
    }

    private func makeViewModel(
        repository: FakeCollectionsRepository,
        cache: InMemoryCollectionsCache = InMemoryCollectionsCache()
    ) -> TVCollectionsViewModel {
        TVCollectionsViewModel(
            getCollectionsUseCase: GetCollectionsUseCase(collectionsRepository: repository),
            getSmartCollectionsUseCase: GetSmartCollectionsUseCase(collectionsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            collectionsCache: cache,
            coverURLResolver: resolver
        )
    }
}
