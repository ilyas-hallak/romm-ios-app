//
//  LocalDeviceDetailViewModelServerLastPlayedTests.swift
//  rommTests
//

import Testing
import Foundation
@testable import romm

/// `refreshServerLastPlayed()` folds the server's `rom_user.last_played` into
/// the already displayed downloads and re-sorts.
private final class StubRomsRepository: PRomsRepository, @unchecked Sendable {
    var lastPlayedById: [Int: Date] = [:]
    var errorToThrow: Error?
    private(set) var requestedIds: [Int] = []

    func getRoms(byIds romIds: [Int]) async throws -> [Rom] {
        if let errorToThrow { throw errorToThrow }
        requestedIds = romIds
        return romIds.compactMap { id in
            guard let lastPlayed = lastPlayedById[id] else { return nil }
            return Rom(id: id, name: "Rom \(id)", platformId: 0, lastPlayed: lastPlayed)
        }
    }

    func getRoms(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, char: String?, orderBy: String?, orderDir: String?, collectionId: Int?) async throws -> PaginatedRomsResponse {
        fatalError("not used in these tests")
    }
    func getRomsWithFilters(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, char: String?, orderBy: String?, orderDir: String?, collectionId: Int?, filters: RomFilters) async throws -> PaginatedRomsResponse {
        fatalError("not used in these tests")
    }
    func getRomDetails(id: Int) async throws -> RomDetails { fatalError("not used in these tests") }
    func toggleRomFavorite(romId: Int, isFavorite: Bool) async throws { fatalError("not used in these tests") }
    func isRomFavorite(romId: Int) async throws -> Bool { fatalError("not used in these tests") }
    func updateLastPlayed(romId: Int) async throws { fatalError("not used in these tests") }
    func searchRoms(query: String) async throws -> [Rom] { fatalError("not used in these tests") }
    func searchRomsLegacy(query: String) async throws -> [Rom] { fatalError("not used in these tests") }
    func getRecommendations(limit: Int) async throws -> [Recommendation] { fatalError("not used in these tests") }
}

@MainActor
struct LocalDeviceDetailViewModelServerLastPlayedTests {

    private func makeViewModel(romsRepository: StubRomsRepository, localROMRepository: RecordingLocalROMRepository) -> LocalDeviceDetailViewModel {
        let factory = MockDependencyFactory(
            romsRepository: romsRepository,
            localROMRepository: localROMRepository
        )
        factory.downloadSortPreferenceRepository = InMemoryDownloadSortPreferenceStore()
        return LocalDeviceDetailViewModel(factory: factory)
    }

    @Test func serverLastPlayedMovesAServerOnlyPlayedROMToTheFront() async {
        let romsRepository = StubRomsRepository()
        romsRepository.lastPlayedById = [2: Date(timeIntervalSince1970: 500)]
        let localROMRepository = RecordingLocalROMRepository()
        let viewModel = makeViewModel(romsRepository: romsRepository, localROMRepository: localROMRepository)
        viewModel.updateSortOption(.lastPlayed)

        viewModel.downloadedROMs = [
            makeDownloadedROM(1, name: "Played Locally", lastPlayedAt: Date(timeIntervalSince1970: 100)),
            makeDownloadedROM(2, name: "Played Only On Another Device")
        ]
        viewModel.romsByPlatform = [
            "Game Boy": viewModel.downloadedROMs
        ]

        await viewModel.refreshServerLastPlayed()

        #expect(viewModel.romsByPlatform["Game Boy"]?.map(\.id) == [2, 1])
        #expect(viewModel.romsByPlatform["Game Boy"]?.first?.lastPlayedAt == Date(timeIntervalSince1970: 500))
        #expect(localROMRepository.recordPlayedBatches == [[2: Date(timeIntervalSince1970: 500)]])
        #expect(Set(romsRepository.requestedIds) == [1, 2])
    }

    @Test func olderServerTimestampDoesNotOverwriteTheNewerLocalOne() async {
        let romsRepository = StubRomsRepository()
        romsRepository.lastPlayedById = [1: Date(timeIntervalSince1970: 50)]
        let localROMRepository = RecordingLocalROMRepository()
        let viewModel = makeViewModel(romsRepository: romsRepository, localROMRepository: localROMRepository)
        viewModel.updateSortOption(.lastPlayed)

        let localTimestamp = Date(timeIntervalSince1970: 300)
        viewModel.downloadedROMs = [makeDownloadedROM(1, name: "Played Locally", lastPlayedAt: localTimestamp)]
        viewModel.romsByPlatform = ["Game Boy": viewModel.downloadedROMs]

        await viewModel.refreshServerLastPlayed()

        #expect(viewModel.romsByPlatform["Game Boy"]?.first?.lastPlayedAt == localTimestamp)
        #expect(localROMRepository.recordPlayedBatches.isEmpty)
    }

    @Test func useCaseFailureLeavesRomsAndDownloadedROMsUnchanged() async {
        let romsRepository = StubRomsRepository()
        romsRepository.errorToThrow = FakeAPIError()
        let localROMRepository = RecordingLocalROMRepository()
        let viewModel = makeViewModel(romsRepository: romsRepository, localROMRepository: localROMRepository)
        viewModel.updateSortOption(.lastPlayed)

        let localTimestamp = Date(timeIntervalSince1970: 300)
        viewModel.downloadedROMs = [makeDownloadedROM(1, name: "Played Locally", lastPlayedAt: localTimestamp)]
        viewModel.romsByPlatform = ["Game Boy": viewModel.downloadedROMs]

        await viewModel.refreshServerLastPlayed()

        #expect(viewModel.romsByPlatform["Game Boy"]?.first?.lastPlayedAt == localTimestamp)
        #expect(viewModel.downloadedROMs.first?.lastPlayedAt == localTimestamp)
        #expect(localROMRepository.recordPlayedBatches.isEmpty)
    }

    @Test func mergeCarriesTheNewTimestampOverToDownloadedROMsToo() async {
        let romsRepository = StubRomsRepository()
        romsRepository.lastPlayedById = [2: Date(timeIntervalSince1970: 500)]
        let localROMRepository = RecordingLocalROMRepository()
        let viewModel = makeViewModel(romsRepository: romsRepository, localROMRepository: localROMRepository)
        viewModel.updateSortOption(.lastPlayed)

        viewModel.downloadedROMs = [
            makeDownloadedROM(1, name: "Played Locally", lastPlayedAt: Date(timeIntervalSince1970: 100)),
            makeDownloadedROM(2, name: "Played Only On Another Device")
        ]
        viewModel.romsByPlatform = ["Game Boy": viewModel.downloadedROMs]

        await viewModel.refreshServerLastPlayed()

        #expect(viewModel.downloadedROMs.first { $0.id == 2 }?.lastPlayedAt == Date(timeIntervalSince1970: 500))
    }
}
