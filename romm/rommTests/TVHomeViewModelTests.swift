//
//  TVHomeViewModelTests.swift
//  rommTests
//
//  Covers TVHomeViewModel.load(): recentlyAdded gets filled from its fake
//  source, a failing recommendations call hides that section without an
//  error, downloadedRomIds comes from the local ROM repository, and both
//  shelves drop titles this Apple TV cannot play when that setting is on
//  (#341, applied to Home as well as Search and the Platforms tab), and the
//  user's own collections show up as their own shelf.
//

import Testing
import Foundation
@testable import romm

@MainActor
struct TVHomeViewModelTests {

    private func makeViewModel(
        roms: FakeHomeRomsRepository = FakeHomeRomsRepository(),
        localROMRepository: FakeHomeLocalROMRepository = FakeHomeLocalROMRepository(),
        collections: FakeCollectionsRepository = FakeCollectionsRepository(),
        collectionsCache: InMemoryCollectionsCache = InMemoryCollectionsCache(),
        showOnlyPlayablePlatforms: Bool = false,
        visibilityPreference: FakeHomePlatformVisibilityPreference? = nil,
        coreAvailable: Bool = true
    ) -> TVHomeViewModel {
        TVHomeViewModel(
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: roms),
            getRecommendationsUseCase: GetRecommendationsUseCase(romsRepository: roms),
            getCollectionsUseCase: GetCollectionsUseCase(collectionsRepository: collections),
            collectionsCache: collectionsCache,
            coverURLResolver: CoverURLResolver(serverURL: nil),
            platformCores: TVPlatformCores(availability: FakeLibretroCoreAvailability(available: coreAvailable)),
            localROMRepository: localROMRepository,
            platformVisibilityPreference: visibilityPreference
                ?? FakeHomePlatformVisibilityPreference(showOnlyPlayablePlatforms: showOnlyPlayablePlatforms)
        )
    }

    @Test func loadFillsRecentlyAdded() async {
        let roms = FakeHomeRomsRepository()
        roms.recentlyAdded = [Rom(id: 2, name: "Secret of Mana", platformId: 1, platformSlug: "gb")]
        let viewModel = makeViewModel(roms: roms)

        await viewModel.load()

        #expect(viewModel.recentlyAdded.map(\.id) == [2])
        #expect(viewModel.isLoadingRecentlyAdded == false)
    }

    /// Home loads again after Back from a detail screen. Swapping the shelves for
    /// skeletons then would drop the focused card.
    @Test func loadingAgainKeepsTheFilledShelvesOnScreen() async {
        let rom = Rom(id: 2, name: "Secret of Mana", platformId: 1, isPlayable: true, platformSlug: "gb")
        let roms = FakeHomeRomsRepository()
        roms.recentlyAdded = [rom]
        roms.recommendations = [Recommendation(rom: rom, seedRomName: nil)]
        let viewModel = makeViewModel(roms: roms)
        await viewModel.load()

        var showedSkeletons: Bool?
        roms.onFetch = { @MainActor in
            showedSkeletons = viewModel.isLoadingRecentlyAdded || viewModel.isLoadingRecommendations
        }
        await viewModel.load()

        #expect(showedSkeletons == false)
        #expect(viewModel.recommendations.map(\.id) == [2])
    }

    @Test func aFailedReloadKeepsWhatIsOnScreen() async {
        let rom = Rom(id: 2, name: "Secret of Mana", platformId: 1, isPlayable: true, platformSlug: "gb")
        let roms = FakeHomeRomsRepository()
        roms.recentlyAdded = [rom]
        roms.recommendations = [Recommendation(rom: rom, seedRomName: nil)]
        let collections = FakeCollectionsRepository()
        collections.collections = [.fixture(id: 1, name: "Couch", romIds: [1])]
        let viewModel = makeViewModel(roms: roms, collections: collections)
        await viewModel.load()

        roms.recentlyAddedErrorToThrow = FakeHomeError()
        roms.recommendationsErrorToThrow = FakeHomeError()
        collections.collectionsError = URLError(.notConnectedToInternet)
        await viewModel.load()

        #expect(viewModel.recentlyAdded.map(\.id) == [2])
        #expect(viewModel.recommendations.map(\.id) == [2])
        #expect(viewModel.collections.map(\.name) == ["Couch"])
    }

    /// The setting and the downloads change on this Apple TV, so they count
    /// without the server too.
    @Test func aFailedReloadStillFollowsTheSettingAndTheDownloads() async {
        let ps2 = Rom(id: 2, name: "Gran Turismo 4", platformId: 2, isPlayable: true, platformSlug: "ps2")
        let roms = FakeHomeRomsRepository()
        roms.recentlyAdded = [ps2]
        roms.recommendations = [Recommendation(rom: ps2, seedRomName: nil)]
        let collections = FakeCollectionsRepository()
        collections.collections = [.fixture(id: 1, name: "Couch", romIds: [1])]
        let local = FakeHomeLocalROMRepository()
        local.downloadedROMs = [makeDownloadedROM(id: 1)]
        let visibility = FakeHomePlatformVisibilityPreference(showOnlyPlayablePlatforms: false)
        let viewModel = makeViewModel(
            roms: roms, localROMRepository: local, collections: collections, visibilityPreference: visibility
        )
        await viewModel.load()
        #expect(viewModel.recentlyAdded.map(\.id) == [2])
        #expect(viewModel.collections.map(\.downloadedCount) == [1])

        roms.recentlyAddedErrorToThrow = FakeHomeError()
        roms.recommendationsErrorToThrow = FakeHomeError()
        collections.collectionsError = URLError(.notConnectedToInternet)
        visibility.showOnlyPlayablePlatforms = true
        local.downloadedROMs = []
        await viewModel.load()

        #expect(viewModel.recentlyAdded.isEmpty)
        #expect(viewModel.recommendations.isEmpty)
        #expect(viewModel.collections.map(\.downloadedCount) == [0])
    }

    /// Opening a card early cancels the first load. The next one has to show
    /// skeletons again, not a missing shelf.
    @Test func aCancelledFirstLoadStaysLoading() async {
        let roms = FakeHomeRomsRepository()
        roms.recentlyAddedErrorToThrow = FakeHomeError()
        roms.recommendationsErrorToThrow = FakeHomeError()
        let viewModel = makeViewModel(roms: roms)

        let load = Task { await viewModel.load() }
        load.cancel()
        await load.value

        #expect(viewModel.isLoadingRecentlyAdded)
        #expect(viewModel.isLoadingRecommendations)
    }

    @Test func loadFillsTheCollectionsShelfWithOwnNonEmptyCollections() async {
        let collections = FakeCollectionsRepository()
        collections.collections = [
            .fixture(id: 1, name: "Couch", romIds: [1]),
            .fixture(id: 2, name: "Empty", romIds: []),
            .fixture(id: 3, name: "Favorites", romIds: [2], isFavorite: true)
        ]
        let viewModel = makeViewModel(collections: collections)

        await viewModel.load()

        #expect(viewModel.collections.map(\.name) == ["Favorites", "Couch"])
    }

    @Test func loadFallsBackToCachedCollectionsWhenOffline() async {
        let collections = FakeCollectionsRepository()
        collections.collectionsError = URLError(.notConnectedToInternet)
        let cache = InMemoryCollectionsCache()
        cache.storedSnapshot = CollectionsSnapshot(collections: [.fixture(id: 1, name: "Couch", romIds: [1])], smartCollections: [])
        let viewModel = makeViewModel(collections: collections, collectionsCache: cache)

        await viewModel.load()

        #expect(viewModel.collections.map(\.name) == ["Couch"])
    }

    @Test func loadHidesTheCollectionsShelfWhenCollectionsFail() async {
        let collections = FakeCollectionsRepository()
        collections.collectionsError = URLError(.notConnectedToInternet)
        let roms = FakeHomeRomsRepository()
        roms.recentlyAdded = [Rom(id: 2, name: "Secret of Mana", platformId: 1, platformSlug: "gb")]
        let viewModel = makeViewModel(roms: roms, collections: collections)

        await viewModel.load()

        #expect(viewModel.collections.isEmpty)
        #expect(viewModel.recentlyAdded.map(\.id) == [2])
    }

    @Test func loadHidesRecommendationsWhenEndpointFailsWithoutSettingAPageError() async {
        let roms = FakeHomeRomsRepository()
        roms.recommendationsErrorToThrow = FakeHomeError()
        let viewModel = makeViewModel(roms: roms)

        await viewModel.load()

        #expect(viewModel.recommendations.isEmpty)
        #expect(viewModel.isLoadingRecommendations == false)
    }

    @Test func loadReadsDownloadedRomIdsFromTheLocalRepository() async {
        let localROMRepository = FakeHomeLocalROMRepository()
        localROMRepository.downloadedROMs = [
            makeDownloadedROM(id: 1),
            makeDownloadedROM(id: 7)
        ]
        let viewModel = makeViewModel(localROMRepository: localROMRepository)

        await viewModel.load()

        #expect(viewModel.downloadedRomIds == [1, 7])
    }

    @Test func recentlyAddedDropsUnplayablePlatformsWhenTheSettingIsOn() async {
        let roms = FakeHomeRomsRepository()
        roms.recentlyAdded = [
            Rom(id: 1, name: "Pokemon Red", platformId: 1, platformSlug: "gb"),
            Rom(id: 2, name: "Gran Turismo 4", platformId: 2, platformSlug: "ps2")
        ]
        let viewModel = makeViewModel(roms: roms, showOnlyPlayablePlatforms: true)

        await viewModel.load()

        #expect(viewModel.recentlyAdded.map(\.id) == [1])
    }

    @Test func recommendationsDropUnplayablePlatformsWhenTheSettingIsOn() async {
        let roms = FakeHomeRomsRepository()
        roms.recommendations = [
            Recommendation(rom: Rom(id: 1, name: "Pokemon Red", platformId: 1, isPlayable: true, platformSlug: "gb"), seedRomName: nil),
            Recommendation(rom: Rom(id: 2, name: "Gran Turismo 4", platformId: 2, isPlayable: true, platformSlug: "ps2"), seedRomName: nil)
        ]
        let viewModel = makeViewModel(roms: roms, showOnlyPlayablePlatforms: true)

        await viewModel.load()

        #expect(viewModel.recommendations.map(\.id) == [1])
    }

    @Test func recentlyAddedAsksTheServerToLeaveOutRomsWithoutAFile() async {
        let roms = FakeHomeRomsRepository()
        let viewModel = makeViewModel(roms: roms)

        await viewModel.load()

        #expect(roms.missingFilterRequests == [false])
    }

    @Test func recommendationsDropRomsWhoseFileIsMissingOnTheServer() async {
        let roms = FakeHomeRomsRepository()
        roms.recommendations = [
            Recommendation(rom: Rom(id: 1, name: "Crash Bash", platformId: 1, isPlayable: false, platformSlug: "psx"), seedRomName: nil),
            Recommendation(rom: Rom(id: 2, name: "Crash Bash", platformId: 1, isPlayable: true, platformSlug: "psx"), seedRomName: nil)
        ]
        let viewModel = makeViewModel(roms: roms)

        await viewModel.load()

        #expect(viewModel.recommendations.map(\.id) == [2])
    }

    @Test func bothShelvesKeepEveryTitleWhenTheSettingIsOff() async {
        let roms = FakeHomeRomsRepository()
        roms.recentlyAdded = [Rom(id: 2, name: "Gran Turismo 4", platformId: 2, platformSlug: "ps2")]
        roms.recommendations = [
            Recommendation(rom: Rom(id: 3, name: "Gran Turismo 4", platformId: 2, isPlayable: true, platformSlug: "ps2"), seedRomName: nil)
        ]
        let viewModel = makeViewModel(roms: roms, showOnlyPlayablePlatforms: false)

        await viewModel.load()

        #expect(viewModel.recentlyAdded.map(\.id) == [2])
        #expect(viewModel.recommendations.map(\.id) == [3])
    }
}

// MARK: - Test doubles

private struct FakeHomeError: Error {}

private func makeDownloadedROM(id: Int) -> DownloadedROM {
    DownloadedROM(
        id: id,
        name: "Rom \(id)",
        platformName: "Game Boy",
        platformSlug: "gb",
        downloadedAt: Date(timeIntervalSince1970: 0),
        totalSizeBytes: 0,
        localDirectory: "Game Boy/Rom \(id)",
        files: [],
        urlCover: nil
    )
}

private final class FakeHomeRomsRepository: PRomsRepository, @unchecked Sendable {
    var recentlyAdded: [Rom] = []
    var recommendations: [Recommendation] = []
    var recentlyAddedErrorToThrow: Error?
    var recommendationsErrorToThrow: Error?
    var onFetch: @Sendable () async -> Void = {}
    private(set) var missingFilterRequests: [Bool?] = []

    func getRomsWithFilters(
        platformId: Int?,
        searchTerm: String?,
        limit: Int,
        offset: Int,
        char: String?,
        orderBy: String?,
        orderDir: String?,
        collectionId: Int?,
        filters: RomFilters
    ) async throws -> PaginatedRomsResponse {
        missingFilterRequests.append(filters.missing)
        await onFetch()
        if let recentlyAddedErrorToThrow {
            throw recentlyAddedErrorToThrow
        }
        return PaginatedRomsResponse(roms: recentlyAdded, total: recentlyAdded.count, limit: limit, offset: offset)
    }

    func getRoms(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, char: String?, orderBy: String?, orderDir: String?, collectionId: Int?) async throws -> PaginatedRomsResponse {
        fatalError("not used in these tests")
    }
    func getRomDetails(id: Int) async throws -> RomDetails { fatalError("not used in these tests") }
    func getRoms(byIds romIds: [Int]) async throws -> [Rom] { fatalError("not used in these tests") }
    func toggleRomFavorite(romId: Int, isFavorite: Bool) async throws { fatalError("not used in these tests") }
    func isRomFavorite(romId: Int) async throws -> Bool { fatalError("not used in these tests") }
    func updateLastPlayed(romId: Int) async throws { fatalError("not used in these tests") }
    func searchRoms(query: String) async throws -> [Rom] { fatalError("not used in these tests") }
    func searchRomsLegacy(query: String) async throws -> [Rom] { fatalError("not used in these tests") }

    func getRecommendations(limit: Int) async throws -> [Recommendation] {
        if let recommendationsErrorToThrow {
            throw recommendationsErrorToThrow
        }
        return recommendations
    }
}

private final class FakeHomeLocalROMRepository: PLocalROMRepository, @unchecked Sendable {
    var downloadedROMs: [DownloadedROM] = []
    let romsBaseURL = URL(fileURLWithPath: "/tmp")

    func getAllDownloadedROMs() throws -> [DownloadedROM] { downloadedROMs }
    func getDownloadedROMsByPlatform() throws -> [String: [DownloadedROM]] { [:] }
    func getDownloadedROM(byId id: Int) throws -> DownloadedROM? { downloadedROMs.first { $0.id == id } }
    func saveDownloadedROM(_ rom: DownloadedROM) throws {}
    func deleteDownloadedROM(_ rom: DownloadedROM) throws {}
    func getTotalDownloadedSize() throws -> Int64 { 0 }
    func getDownloadedROMsCount() throws -> Int { downloadedROMs.count }
}

private struct FakeLibretroCoreAvailability: PLibretroCoreAvailability {
    var available: Bool
    func isAvailable(_ core: LibretroCore) -> Bool { available }
}

private final class FakeHomePlatformVisibilityPreference: PTVPlatformVisibilityPreference {
    var showOnlyPlayablePlatforms: Bool

    init(showOnlyPlayablePlatforms: Bool) {
        self.showOnlyPlayablePlatforms = showOnlyPlayablePlatforms
    }
}
