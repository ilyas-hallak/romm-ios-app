import Foundation
import Testing
@testable import romm

/// Answers like the server: a page of the matching names plus, unless it was a
/// search, the offset at which each letter starts.
private final class LibraryRepository: PRomsRepository, @unchecked Sendable {
    /// 2 names with a digit, then 80 each for A, B and C.
    private let names = ["1942", "3 Ninjas"] + ["A", "B", "C"].flatMap { letter in
        (0..<80).map { "\(letter)\($0)" }
    }

    func getRoms(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, orderBy: String?, orderDir: String?, collectionId: Int?) async throws -> PaginatedRomsResponse {
        let matches = names.filter { name in searchTerm.map(name.contains) ?? true }
        let page = matches.dropFirst(offset).prefix(limit).map { name in
            Rom(id: names.firstIndex(of: name)!, name: name, platformId: 1)
        }
        let index = ["0": 0, "a": 2, "b": 82, "c": 162]
        return PaginatedRomsResponse(
            roms: Array(page), total: matches.count, limit: limit, offset: offset,
            charIndex: searchTerm == nil ? index : [:]
        )
    }

    func getRomsWithFilters(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, orderBy: String?, orderDir: String?, collectionId: Int?, filters: RomFilters) async throws -> PaginatedRomsResponse {
        try await getRoms(platformId: platformId, searchTerm: searchTerm, limit: limit, offset: offset, orderBy: orderBy, orderDir: orderDir, collectionId: collectionId)
    }

    func getRomDetails(id: Int) async throws -> RomDetails { fatalError("not used in these tests") }
    func getRoms(byIds romIds: [Int]) async throws -> [Rom] { [] }
    func toggleRomFavorite(romId: Int, isFavorite: Bool) async throws {}
    func isRomFavorite(romId: Int) async throws -> Bool { false }
    func updateLastPlayed(romId: Int) async throws {}
    func searchRoms(query: String) async throws -> [Rom] { [] }
    func searchRomsLegacy(query: String) async throws -> [Rom] { [] }
    func getRecommendations(limit: Int) async throws -> [Recommendation] { [] }
}

@MainActor
struct PlatformRomListTests {

    private let viewModel = PlatformDetailViewModel(
        factory: MockDependencyFactory(romsRepository: LibraryRepository())
    )

    private var names: [String] {
        guard case .loaded(let roms) = viewModel.viewState else { return [] }
        return roms.map(\.name)
    }

    @Test func aLetterStillJumpsToItsFirstGameAfterMorePagesWereLoaded() async {
        await viewModel.loadRoms(for: 1)
        await viewModel.loadMoreRomsIfNeeded()
        await viewModel.loadMoreRomsIfNeeded()

        await viewModel.jump(to: "B")
        #expect(names.first == "B0")

        await viewModel.jump(to: "#")
        #expect(names.first == "1942")
    }

    @Test func scrollingOnAfterAJumpKeepsTheGamesAlreadyShown() async {
        await viewModel.loadRoms(for: 1)
        await viewModel.jump(to: "B")
        await viewModel.loadMoreRomsIfNeeded()

        #expect(names.first == "B0")
        #expect(names.contains("C0"))
    }

    @Test func furtherPagesOfASearchOnlyHoldMatches() async {
        await viewModel.loadRoms(for: 1)
        await viewModel.searchRoms(query: "A")
        await viewModel.loadMoreRomsIfNeeded()

        #expect(names.count == 80)
        #expect(names.allSatisfy { $0.hasPrefix("A") })
    }

    @Test func clearingASearchWithoutResultsBringsTheListBack() async {
        await viewModel.loadRoms(for: 1)
        await viewModel.searchRoms(query: "Selda")
        guard case .empty = viewModel.viewState else {
            Issue.record("expected no results")
            return
        }

        await viewModel.searchRoms(query: "")
        #expect(names.first == "1942")
    }
}

@MainActor
struct CollectionRomListTests {

    @Test func aLetterJumpsToItsFirstGame() async {
        let viewModel = CollectionDetailViewModel(
            collectionId: 1,
            factory: MockDependencyFactory(romsRepository: LibraryRepository())
        )
        await viewModel.loadRoms()
        await viewModel.loadMoreRomsIfNeeded()
        await viewModel.jump(to: "C")

        guard case .loaded(let roms) = viewModel.viewState else {
            Issue.record("expected games")
            return
        }
        #expect(roms.first?.name == "C0")
    }
}

private final class IndexRequestClient: StubRommAPIClient, @unchecked Sendable {
    private(set) var withCharIndex: Bool?

    override func getRomsWithFilters(searchTerm: String?, platformId: Int?, collectionId: Int?, limit: Int, offset: Int?, withCharIndex: Bool?, orderBy: String?, orderDir: String?, filters: RomFilters) async throws -> CustomLimitOffsetPageSimpleRomSchema {
        self.withCharIndex = withCharIndex
        return CustomLimitOffsetPageSimpleRomSchema(items: [], total: 0, limit: limit, offset: offset, charIndex: [:])
    }
}

@MainActor
struct LetterIndexRequestTests {

    /// For other sorts the index holds years or platforms, not letters.
    @Test(arguments: [("name", true), ("created_at", false)])
    func lettersAreOnlyAskedForWhenSortedByName(orderBy: String, expected: Bool) async throws {
        let client = IndexRequestClient()

        _ = try await RomsRepository(apiClient: client)
            .getRomsWithFilters(platformId: 1, searchTerm: nil, limit: 10, orderBy: orderBy, filters: .empty)

        #expect(client.withCharIndex == expected)
    }
}
