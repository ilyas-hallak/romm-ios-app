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
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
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
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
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
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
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
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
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
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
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
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )

        await viewModel.load()
        let lastRom = try #require(viewModel.roms.last)

        await viewModel.loadMoreIfNeeded(currentRom: lastRom)

        #expect(viewModel.roms.count == 60)
        #expect(viewModel.roms.map(\.id) == Array(0..<60))
        #expect(viewModel.errorMessage != nil)
    }

    // MARK: - Sorting and filtering (#336)

    @Test func defaultSortIsNameAscendingAndIsSentToTheServer() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 10
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )

        await viewModel.load()

        #expect(viewModel.sortOption == .nameAscending)
        #expect(repository.orderByRequests == ["name"])
        #expect(repository.orderDirRequests == ["asc"])
    }

    @Test func changingSortReloadsFromOffsetZeroWithTheNewOrder() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 150
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()

        await viewModel.updateSort(.recentlyAdded)

        #expect(viewModel.sortOption == .recentlyAdded)
        #expect(viewModel.roms.count == 60)
        #expect(repository.orderByRequests == ["name", "id"])
        #expect(repository.orderDirRequests == ["asc", "desc"])
        #expect(repository.pageRequests.last == PageRequest(offset: 0, limit: 60))
    }

    @Test func recentlyPlayedSortSendsTheLastPlayedFilterToTheServer() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 10
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()

        await viewModel.updateSort(.recentlyPlayed)

        #expect(repository.lastPlayedFilterRequests == [nil, true])
    }

    @Test func sortAndFilterChoicesArePersistedPerPlatform() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 10
        let preferenceRepository = FakeSortFilterPreferenceRepository()
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: preferenceRepository
        )
        await viewModel.load()

        await viewModel.updateSort(.rating)
        await viewModel.updateFilters(TVLibraryFilterOptions(downloadedOnly: false, favouritesOnly: true))

        #expect(preferenceRepository.savedSortOptionPlatformIds == [1])
        #expect(preferenceRepository.savedSortOptionValues == [.rating])
        #expect(preferenceRepository.savedFilterOptionPlatformIds == [1])
        #expect(preferenceRepository.savedFilterOptionValues == [TVLibraryFilterOptions(favouritesOnly: true)])
    }

    @Test func loadReadsThePersistedSortAndFilterForThisPlatform() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 10
        let preferenceRepository = FakeSortFilterPreferenceRepository()
        preferenceRepository.sortOptionsByPlatformId[1] = .rating
        preferenceRepository.filterOptionsByPlatformId[1] = TVLibraryFilterOptions(favouritesOnly: true)

        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: preferenceRepository
        )

        #expect(viewModel.sortOption == .rating)
        #expect(viewModel.filterOptions.favouritesOnly == true)

        await viewModel.load()

        #expect(repository.orderByRequests == ["average_rating"])
        #expect(repository.favouriteFilterRequests == [true])
    }

    @Test func downloadedOnlyFilterShowsOnlyDownloadedRomsButKeepsTheFullListLoaded() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 10
        let localRepository = RecordingLocalROMRepository()
        localRepository.downloadedROMs = [makeDownloadedROM(id: 2), makeDownloadedROM(id: 5)]
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: localRepository,
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()

        await viewModel.updateFilters(TVLibraryFilterOptions(downloadedOnly: true))

        #expect(viewModel.roms.count == 10)
        #expect(viewModel.visibleRoms.map(\.id) == [2, 5])
    }

    @Test func downloadedOnlyFilterKeepsFetchingPagesUntilAMatchAppears() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 180
        let localRepository = RecordingLocalROMRepository()
        // Only on the third page (offset 120..<180).
        localRepository.downloadedROMs = [makeDownloadedROM(id: 125)]
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: localRepository,
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()

        await viewModel.updateFilters(TVLibraryFilterOptions(downloadedOnly: true))

        #expect(viewModel.visibleRoms.map(\.id) == [125])
        #expect(viewModel.roms.count == 180)
        #expect(repository.pageRequests == [
            PageRequest(offset: 0, limit: 60), // the initial, unfiltered load()
            PageRequest(offset: 0, limit: 60),
            PageRequest(offset: 60, limit: 60),
            PageRequest(offset: 120, limit: 60)
        ])
    }

    @Test func downloadedOnlyFilterStopsFetchingOnceTheServerRunsOut() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 70
        let localRepository = RecordingLocalROMRepository()
        // No downloaded ROM exists at all, nothing to find.
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: localRepository,
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()

        await viewModel.updateFilters(TVLibraryFilterOptions(downloadedOnly: true))

        #expect(viewModel.visibleRoms.isEmpty)
        #expect(viewModel.roms.count == 70)
        #expect(repository.pageRequests == [
            PageRequest(offset: 0, limit: 60), // the initial, unfiltered load()
            PageRequest(offset: 0, limit: 60),
            PageRequest(offset: 60, limit: 60)
        ])
    }

    // MARK: - A-Z jump bar (#336)

    @Test func jumpBarIsHiddenBelowTheMinimumCount() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 39
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()

        #expect(viewModel.showsLetterJumpBar == false)
    }

    @Test func jumpBarShowsAtTheMinimumCount() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 40
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()

        #expect(viewModel.showsLetterJumpBar)
    }

    @Test func jumpBarIsHiddenWhenSortIsNotName() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 100
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()
        #expect(viewModel.showsLetterJumpBar)

        await viewModel.updateSort(.rating)

        #expect(viewModel.showsLetterJumpBar == false)
    }

    @Test func jumpBarIsHiddenWhenDownloadedOnlyFilterIsActive() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 100
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()

        await viewModel.updateFilters(TVLibraryFilterOptions(downloadedOnly: true))

        #expect(viewModel.showsLetterJumpBar == false)
    }

    @Test func availableJumpLettersComesFromTheServerCharIndex() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 100
        repository.charIndexToReturn = ["A": 5, "M": 3, "#": 2]
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()

        #expect(viewModel.availableJumpLetters == ["#", "A", "M"])
    }

    @Test func jumpingToALetterFetchesStartingAtItsComputedOffset() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 35
        // The index maps each letter straight to its starting offset, not a count.
        repository.charIndexToReturn = ["A": 0, "M": 10, "Z": 30]
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()
        #expect(viewModel.roms.map(\.id) == Array(0..<35))

        await viewModel.jumpToLetter("M")

        #expect(viewModel.selectedChar == "M")
        #expect(viewModel.roms.map(\.id) == Array(10..<35))
        #expect(repository.pageRequests.last == PageRequest(offset: 10, limit: 60))
    }

    @Test func jumpingToTheSameLetterAgainClearsTheSelection() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 35
        repository.charIndexToReturn = ["A": 0, "M": 10, "Z": 30]
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()
        await viewModel.jumpToLetter("M")

        await viewModel.jumpToLetter("M")

        #expect(viewModel.selectedChar == nil)
        #expect(viewModel.roms.map(\.id) == Array(0..<35))
        #expect(repository.pageRequests.last == PageRequest(offset: 0, limit: 60))
    }

    @Test func jumpBarStaysAvailableAfterJumpingToALetter() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 100
        repository.charIndexToReturn = ["A": 0, "M": 50]
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()

        await viewModel.jumpToLetter("M")

        // Every page reports the same full total and index, so the bar stays usable.
        #expect(viewModel.showsLetterJumpBar)
        #expect(viewModel.availableJumpLetters == ["A", "M"])
    }

    @Test func changingSortAwayFromNameClearsTheSelectedLetter() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 35
        repository.charIndexToReturn = ["A": 0, "M": 10, "Z": 30]
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()
        await viewModel.jumpToLetter("M")

        await viewModel.updateSort(.rating)

        #expect(viewModel.selectedChar == nil)
        #expect(repository.pageRequests.last == PageRequest(offset: 0, limit: 60))
    }

    @Test func turningOnDownloadedOnlyClearsTheSelectedLetter() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 35
        repository.charIndexToReturn = ["A": 0, "M": 10, "Z": 30]
        let viewModel = TVPlatformLibraryViewModel(
            platform: makePlatform(),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()
        await viewModel.jumpToLetter("M")

        await viewModel.updateFilters(TVLibraryFilterOptions(downloadedOnly: true))

        #expect(viewModel.selectedChar == nil)
    }

    private func makeDownloadedROM(id: Int) -> DownloadedROM {
        DownloadedROM(
            id: id,
            name: "Rom \(id)",
            platformName: "SNES",
            platformSlug: "snes",
            downloadedAt: Date(),
            totalSizeBytes: 0,
            localDirectory: "snes/rom-\(id)",
            files: [],
            urlCover: nil
        )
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
    private(set) var orderByRequests: [String?] = []
    private(set) var orderDirRequests: [String?] = []
    private(set) var favouriteFilterRequests: [Bool?] = []
    private(set) var lastPlayedFilterRequests: [Bool?] = []
    /// What the server would return for the A-Z index. The real API has no way to filter by a
    /// starting character, so every page carries the same full index and total.
    var charIndexToReturn: [String: Int] = [:]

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
        orderByRequests.append(orderBy)
        orderDirRequests.append(orderDir)
        favouriteFilterRequests.append(filters.favourite)
        lastPlayedFilterRequests.append(filters.lastPlayed)

        if let gate {
            await gate.waitToBeOpened()
        }

        if let errorAtOffset, errorAtOffset == offset {
            throw FakeAPIError()
        }

        let start = min(offset, totalRoms)
        let end = min(offset + limit, totalRoms)
        let roms = (start..<end).map { Rom(id: $0, name: "Rom \($0)", platformId: platformId ?? 1) }
        return PaginatedRomsResponse(roms: roms, total: totalRoms, limit: limit, offset: offset, charIndex: charIndexToReturn)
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

/// In-memory `PTVLibrarySortFilterPreferenceRepository` double, also records every write so
/// tests can check which platform id a choice was saved under.
private final class FakeSortFilterPreferenceRepository: PTVLibrarySortFilterPreferenceRepository {
    var sortOptionsByPlatformId: [Int: TVLibrarySortOption] = [:]
    var filterOptionsByPlatformId: [Int: TVLibraryFilterOptions] = [:]
    private(set) var savedSortOptionPlatformIds: [Int] = []
    private(set) var savedSortOptionValues: [TVLibrarySortOption] = []
    private(set) var savedFilterOptionPlatformIds: [Int] = []
    private(set) var savedFilterOptionValues: [TVLibraryFilterOptions] = []

    func sortOption(forPlatformId platformId: Int) -> TVLibrarySortOption {
        sortOptionsByPlatformId[platformId] ?? .nameAscending
    }

    func setSortOption(_ option: TVLibrarySortOption, forPlatformId platformId: Int) {
        sortOptionsByPlatformId[platformId] = option
        savedSortOptionPlatformIds.append(platformId)
        savedSortOptionValues.append(option)
    }

    func filterOptions(forPlatformId platformId: Int) -> TVLibraryFilterOptions {
        filterOptionsByPlatformId[platformId] ?? .none
    }

    func setFilterOptions(_ options: TVLibraryFilterOptions, forPlatformId platformId: Int) {
        filterOptionsByPlatformId[platformId] = options
        savedFilterOptionPlatformIds.append(platformId)
        savedFilterOptionValues.append(options)
    }
}
