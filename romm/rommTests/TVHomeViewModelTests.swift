//
//  TVHomeViewModelTests.swift
//  rommTests
//
//  Covers TVHomeViewModel.load(): recentlyAdded/platformRows get filled
//  from their fake sources, a failing recommendations call hides
//  that section without setting a page-level error, and downloadedRomIds
//  comes from the local ROM repository.
//

import Testing
import Foundation
@testable import romm

@MainActor
struct TVHomeViewModelTests {

    private func makeViewModel(
        roms: FakeHomeRomsRepository = FakeHomeRomsRepository(),
        platforms: FakeHomePlatformsRepository = FakeHomePlatformsRepository(),
        localROMRepository: FakeHomeLocalROMRepository = FakeHomeLocalROMRepository()
    ) -> TVHomeViewModel {
        TVHomeViewModel(
            getPlatformsUseCase: GetPlatformsUseCase(platformsRepository: platforms),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: roms),
            getRecommendationsUseCase: GetRecommendationsUseCase(romsRepository: roms),
            platformCores: TVPlatformCores(availability: FakeLibretroCoreAvailability()),
            localROMRepository: localROMRepository,
            platformVisibilityPreference: FakeHomePlatformVisibilityPreference(showOnlyPlayablePlatforms: false)
        )
    }

    @Test func loadFillsRecentlyAddedAndPlatformRows() async {
        let roms = FakeHomeRomsRepository()
        roms.recentlyAdded = [Rom(id: 2, name: "Secret of Mana", platformId: 1)]
        let platforms = FakeHomePlatformsRepository()
        platforms.platforms = [
            Platform(id: 1, name: "Game Boy", slug: "gb", romCount: 12),
            Platform(id: 2, name: "Empty Platform", slug: "empty", romCount: 0)
        ]
        let viewModel = makeViewModel(roms: roms, platforms: platforms)

        await viewModel.load()

        #expect(viewModel.recentlyAdded.map(\.id) == [2])
        #expect(viewModel.platformRows.map(\.platform.id) == [1])
        #expect(viewModel.isLoadingRecentlyAdded == false)
        #expect(viewModel.isLoadingPlatforms == false)
    }

    @Test func loadHidesRecommendationsWhenEndpointFailsWithoutSettingAPageError() async {
        let roms = FakeHomeRomsRepository()
        roms.recommendationsErrorToThrow = FakeHomeError()
        let platforms = FakeHomePlatformsRepository()
        platforms.platforms = [Platform(id: 1, name: "Game Boy", slug: "gb", romCount: 12)]
        let viewModel = makeViewModel(roms: roms, platforms: platforms)

        await viewModel.load()

        #expect(viewModel.recommendations.isEmpty)
        #expect(viewModel.isLoadingRecommendations == false)
        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.platformRows.map(\.platform.id) == [1])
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

    @Test func loadAnnotatesPlatformRowsWithTheDownloadedCountForTheirSlug() async {
        let platforms = FakeHomePlatformsRepository()
        platforms.platforms = [Platform(id: 1, name: "Game Boy", slug: "gb", romCount: 12)]
        let localROMRepository = FakeHomeLocalROMRepository()
        localROMRepository.downloadedROMs = [makeDownloadedROM(id: 1), makeDownloadedROM(id: 2)]
        let viewModel = makeViewModel(platforms: platforms, localROMRepository: localROMRepository)

        await viewModel.load()

        #expect(viewModel.platformRows.first?.downloadedCount == 2)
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
    var recommendationsErrorToThrow: Error?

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
        PaginatedRomsResponse(roms: recentlyAdded, total: recentlyAdded.count, limit: limit, offset: offset)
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

private final class FakeHomePlatformsRepository: PPlatformsRepository, @unchecked Sendable {
    var platforms: [Platform] = []

    func getPlatforms() async throws -> [Platform] { platforms }
    func addPlatform(name: String, slug: String) async throws -> Platform { fatalError("not used in these tests") }
    func deletePlatform(id: Int) async throws { fatalError("not used in these tests") }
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
    func isAvailable(_ core: LibretroCore) -> Bool { false }
}

private final class FakeHomePlatformVisibilityPreference: PTVPlatformVisibilityPreference {
    var showOnlyPlayablePlatforms: Bool

    init(showOnlyPlayablePlatforms: Bool) {
        self.showOnlyPlayablePlatforms = showOnlyPlayablePlatforms
    }
}
