//
//  TVPlatformLibraryViewModelTests.swift
//  rommTests
//
//  Pagination for the TV platform library grid: `loadMoreIfNeeded` fetches the
//  next page once the given ROM is near the end of what is already loaded.
//

import Testing
import Foundation
@testable import romm

@MainActor
struct TVPlatformLibraryViewModelTests {

    private func makePlatform() -> Platform {
        Platform(id: 1, name: "SNES", slug: "snes")
    }

    @Test func firstPageLoads() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 150
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository()
        )

        await viewModel.load()

        #expect(viewModel.roms.count == 60)
        #expect(viewModel.roms.map(\.id) == Array(0..<60))
        #expect(repository.pageRequests == [PageRequest(offset: 0, limit: 60)])
    }

    @Test func scrollingToTheLastItemLoadsTheNextPageAndAppends() async throws {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 150
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository()
        )

        await viewModel.load()
        let lastRom = try #require(viewModel.roms.last)

        await viewModel.loadMoreIfNeeded(currentRom: lastRom)

        #expect(viewModel.roms.count == 120)
        #expect(viewModel.roms.map(\.id) == Array(0..<120))
        #expect(repository.pageRequests == [
            PageRequest(offset: 0, limit: 60),
            PageRequest(offset: 60, limit: 60)
        ])
    }

    @Test func aRomFarFromTheEndDoesNotTriggerAnotherPage() async throws {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 150
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository()
        )

        await viewModel.load()
        let firstRom = try #require(viewModel.roms.first)

        await viewModel.loadMoreIfNeeded(currentRom: firstRom)

        #expect(viewModel.roms.count == 60)
        #expect(repository.pageRequests.count == 1)
    }

    @Test func noRequestPastTheTotal() async throws {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 70
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository()
        )

        await viewModel.load()
        #expect(viewModel.roms.count == 60)

        let lastRom = try #require(viewModel.roms.last)
        await viewModel.loadMoreIfNeeded(currentRom: lastRom)
        #expect(viewModel.roms.count == 70)
        #expect(repository.pageRequests == [
            PageRequest(offset: 0, limit: 60),
            PageRequest(offset: 60, limit: 60)
        ])

        // Every ROM is now loaded; triggering again must not fetch a third page.
        let veryLastRom = try #require(viewModel.roms.last)
        await viewModel.loadMoreIfNeeded(currentRom: veryLastRom)

        #expect(viewModel.roms.count == 70)
        #expect(repository.pageRequests.count == 2)
    }

    @Test func noDuplicateParallelRequest() async throws {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 150
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository()
        )

        await viewModel.load()
        let lastRom = try #require(viewModel.roms.last)
        let secondToLastRom = viewModel.roms[viewModel.roms.count - 2]

        // Only the page-two request (not the already-finished first page) should block.
        let gate = RequestGate()
        repository.gate = gate

        // Two grid cells near the end can both call this around the same time,
        // before the first page-two request has come back.
        async let first: Void = viewModel.loadMoreIfNeeded(currentRom: lastRom)
        async let second: Void = viewModel.loadMoreIfNeeded(currentRom: secondToLastRom)

        await gate.waitUntilBlocked()
        await gate.open()
        _ = await (first, second)

        #expect(repository.pageRequests == [
            PageRequest(offset: 0, limit: 60),
            PageRequest(offset: 60, limit: 60)
        ])
        #expect(viewModel.roms.count == 120)
    }

    @Test func anErrorOnALaterPageKeepsTheAlreadyLoadedRoms() async throws {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 150
        repository.errorAtOffset = 60
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository()
        )

        await viewModel.load()
        let lastRom = try #require(viewModel.roms.last)

        await viewModel.loadMoreIfNeeded(currentRom: lastRom)

        #expect(viewModel.roms.count == 60)
        #expect(viewModel.roms.map(\.id) == Array(0..<60))
        #expect(viewModel.errorMessage != nil)
    }
}

// MARK: - Test doubles

private struct PageRequest: Equatable {
    let offset: Int
    let limit: Int
}

/// Lets a test suspend a repository call until it has observed the caller block on it,
/// to exercise two concurrent callers racing for the same in-flight request.
private actor RequestGate {
    private var blockedContinuation: CheckedContinuation<Void, Never>?
    private var openContinuation: CheckedContinuation<Void, Never>?
    private var isBlocked = false
    private var isOpened = false

    func waitToBeOpened() async {
        if isOpened { return }
        await withCheckedContinuation { continuation in
            openContinuation = continuation
            isBlocked = true
            blockedContinuation?.resume()
            blockedContinuation = nil
        }
    }

    func waitUntilBlocked() async {
        if isBlocked { return }
        await withCheckedContinuation { continuation in
            blockedContinuation = continuation
        }
    }

    func open() {
        isOpened = true
        openContinuation?.resume()
        openContinuation = nil
    }
}

/// Minimal `PRomsRepository` double that pages through a fixed-size fixture list of ROMs.
private final class FakePaginatedRomsRepository: PRomsRepository, @unchecked Sendable {
    var totalRoms = 0
    var errorAtOffset: Int?
    var gate: RequestGate?
    private(set) var pageRequests: [PageRequest] = []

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
        pageRequests.append(PageRequest(offset: offset, limit: limit))

        if let gate {
            await gate.waitToBeOpened()
        }

        if let errorAtOffset, errorAtOffset == offset {
            throw FakeAPIError()
        }

        let start = min(offset, totalRoms)
        let end = min(offset + limit, totalRoms)
        let roms = (start..<end).map { Rom(id: $0, name: "Rom \($0)", platformId: platformId ?? 1) }
        return PaginatedRomsResponse(roms: roms, total: totalRoms, limit: limit, offset: offset)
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
    func getRecommendations(limit: Int) async throws -> [Recommendation] { fatalError("not used in these tests") }
}
