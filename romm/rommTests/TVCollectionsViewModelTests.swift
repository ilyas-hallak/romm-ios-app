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
                collection(id: 1, name: "Zelda Marathon", romIds: [1]),
                collection(id: 2, name: "Favorites", romIds: [2], isFavorite: true),
                collection(id: 3, name: "Arcade Night", romIds: [3])
            ],
            smartCollections: [collection(id: 1, name: "Unplayed", romIds: [4], isSmart: true)],
            downloadedRomIds: [],
            resolver: resolver
        )

        #expect(sections.map(\.title) == ["Your Collections", "Smart Collections"])
        #expect(sections.first?.rows.map(\.name) == ["Favorites", "Arcade Night", "Zelda Marathon"])
    }

    @Test func emptyCollectionsAndEmptySectionsAreLeftOut() {
        let sections = TVCollectionsViewModel.sections(
            collections: [collection(id: 1, name: "Empty", romIds: [])],
            smartCollections: [],
            downloadedRomIds: [],
            resolver: resolver
        )

        #expect(sections.isEmpty)
    }

    @Test func smartAndOwnCollectionWithTheSameIdStayApart() {
        let sections = TVCollectionsViewModel.sections(
            collections: [collection(id: 7, name: "Own", romIds: [1])],
            smartCollections: [collection(id: 7, name: "Smart", romIds: [1], isSmart: true)],
            downloadedRomIds: [],
            resolver: resolver
        )

        let ids = sections.flatMap(\.rows).map(\.id)
        #expect(Set(ids).count == 2)
    }

    @Test func rowCountsGamesOnThisAppleTVAndResolvesCovers() {
        let sections = TVCollectionsViewModel.sections(
            collections: [
                collection(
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
        repository.collections = [collection(id: 1, name: "Couch", romIds: [1])]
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

    private func makeViewModel(repository: FakeCollectionsRepository) -> TVCollectionsViewModel {
        TVCollectionsViewModel(
            getCollectionsUseCase: GetCollectionsUseCase(collectionsRepository: repository),
            getSmartCollectionsUseCase: GetSmartCollectionsUseCase(collectionsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            coverURLResolver: resolver
        )
    }

    private func collection(
        id: Int,
        name: String,
        romIds: Set<Int>,
        isFavorite: Bool = false,
        isSmart: Bool = false,
        covers: [String] = []
    ) -> Collection {
        Collection(
            id: id,
            name: name,
            description: "",
            romIds: romIds,
            romCount: romIds.count,
            urlCover: nil,
            pathCoversSmall: covers,
            userId: 1,
            userUsername: "player",
            isPublic: false,
            isFavorite: isFavorite,
            isVirtual: false,
            isSmart: isSmart,
            createdAt: "",
            updatedAt: ""
        )
    }
}

private final class FakeCollectionsRepository: PCollectionsRepository {
    var collections: [Collection] = []
    var smartCollections: [Collection] = []
    var collectionsError: Error?
    var smartError: Error?

    func getCollections(limit: Int?, offset: Int?) async throws -> [Collection] {
        if let collectionsError { throw collectionsError }
        return collections
    }

    func getSmartCollections() async throws -> [Collection] {
        if let smartError { throw smartError }
        return smartCollections
    }

    func getVirtualCollections(type: String, limit: Int?) async throws -> [VirtualCollection] { [] }
    func getCollection(id: Int) async throws -> Collection { fatalError("not used in these tests") }
    func getVirtualCollection(id: String) async throws -> VirtualCollection { fatalError("not used in these tests") }
    func createCollection(data: CreateCollectionData) async throws -> Collection { fatalError("not used in these tests") }
    func updateCollection(id: Int, name: String, description: String, isPublic: Bool, romIds: [Int]) async throws -> Collection {
        fatalError("not used in these tests")
    }
    func deleteCollection(id: Int) async throws {}
}
