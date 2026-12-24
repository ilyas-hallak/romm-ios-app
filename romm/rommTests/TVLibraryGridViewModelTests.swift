//
//  TVLibraryGridViewModelTests.swift
//  rommTests
//
//  Pagination for the TV library grid: `loadMoreIfNeeded` fetches the
//  next page once the given ROM is near the end of what is already loaded.
//

import Testing
import Foundation
@testable import romm

@MainActor
struct TVLibraryGridViewModelTests {

    private func makePlatform() -> Platform {
        Platform(id: 1, name: "SNES", slug: "snes")
    }

    @Test func firstPageLoads() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 150
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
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
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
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
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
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
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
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
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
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
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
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

    @Test func aPageStillLoadingWhenTheSortChangesIsDropped() async throws {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 150
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()
        let lastRom = try #require(viewModel.roms.last)
        let gate = RequestGate()
        repository.gate = gate

        async let oldPage: Void = viewModel.loadMoreIfNeeded(currentRom: lastRom)
        await gate.waitUntilBlocked()
        repository.gate = nil
        await viewModel.updateSort(.recentlyAdded)
        await gate.open()
        await oldPage

        #expect(viewModel.roms.map(\.id) == Array(0..<60))

        // The next page follows the new list, not the dropped page.
        let newLastRom = try #require(viewModel.roms.last)
        await viewModel.loadMoreIfNeeded(currentRom: newLastRom)
        #expect(viewModel.roms.map(\.id) == Array(0..<120))
    }

    @Test func onlyTheLatestOfTwoQuickSortChangesFillsTheGrid() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 150
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()
        let gate = RequestGate()
        repository.gate = gate

        async let first: Void = viewModel.updateSort(.recentlyAdded)
        await gate.waitUntilBlocked()
        repository.gate = nil
        await viewModel.updateSort(.nameAscending)
        await gate.open()
        await first

        #expect(viewModel.roms.map(\.id) == Array(0..<60))
        #expect(viewModel.sortOption == .nameAscending)
        #expect(!viewModel.isLoading)
    }

    @Test func defaultSortIsNameAscendingAndIsSentToTheServer() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 10
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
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
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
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
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()

        await viewModel.updateSort(.recentlyPlayed)

        #expect(repository.lastPlayedFilterRequests == [nil, true])
    }

    /// With meta id grouping the server picks one ROM per group. Without this
    /// filter it can pick an entry whose file is gone and hide the real one (#358).
    @Test func everyPageAsksTheServerToLeaveOutRomsWithoutAFile() async throws {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 150
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()
        let lastRom = try #require(viewModel.roms.last)

        await viewModel.loadMoreIfNeeded(currentRom: lastRom)
        await viewModel.updateSort(.rating)

        #expect(repository.missingFilterRequests == [false, false, false])
    }

    @Test func sortAndFilterChoicesArePersistedPerPlatform() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 10
        let preferenceRepository = FakeSortFilterPreferenceRepository()
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: preferenceRepository
        )
        await viewModel.load()

        await viewModel.updateSort(.rating)
        await viewModel.updateFilters(TVLibraryFilterOptions(downloadedOnly: false, favouritesOnly: true))

        #expect(preferenceRepository.savedSortOptionKeys == ["1"])
        #expect(preferenceRepository.savedSortOptionValues == [.rating])
        #expect(preferenceRepository.savedFilterOptionKeys == ["1"])
        #expect(preferenceRepository.savedFilterOptionValues == [TVLibraryFilterOptions(favouritesOnly: true)])
    }

    @Test func loadReadsThePersistedSortAndFilterForThisPlatform() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 10
        let preferenceRepository = FakeSortFilterPreferenceRepository()
        preferenceRepository.sortOptionsByKey["1"] = .rating
        preferenceRepository.filterOptionsByKey["1"] = TVLibraryFilterOptions(favouritesOnly: true)

        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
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
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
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
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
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
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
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

    @Test func loadingAgainAfterReturningFromADetailScreenKeepsTheAlreadyLoadedRoms() async throws {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 150
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: RecordingLocalROMRepository(),
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )
        await viewModel.load()
        let lastRom = try #require(viewModel.roms.last)
        await viewModel.loadMoreIfNeeded(currentRom: lastRom)

        // The grid's view re-runs `.task { await viewModel.load() }` every time the
        // pushed detail screen is popped back to it.
        await viewModel.load()

        #expect(viewModel.roms.count == 120)
        #expect(repository.pageRequests == [
            PageRequest(offset: 0, limit: 60),
            PageRequest(offset: 60, limit: 60)
        ])
    }

    @Test func aCollectionAsksTheServerForThatCollectionOnly() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 3
        let viewModel = makeCollectionViewModel(row: makeCollectionRow(id: 4, isSmart: false), repository: repository)

        await viewModel.load()

        #expect(repository.platformIdRequests == [nil])
        #expect(repository.collectionIdRequests == [4])
        #expect(repository.smartCollectionIdRequests == [nil])
    }

    @Test func aSmartCollectionAsksTheServerThroughItsOwnFilter() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 3
        let viewModel = makeCollectionViewModel(row: makeCollectionRow(id: 4, isSmart: true), repository: repository)

        await viewModel.load()

        #expect(repository.collectionIdRequests == [nil])
        #expect(repository.smartCollectionIdRequests == [4])
    }

    @Test func aCollectionKeepsItsOwnSortChoiceApartFromPlatforms() async {
        let preferenceRepository = FakeSortFilterPreferenceRepository()
        let viewModel = makeCollectionViewModel(
            row: makeCollectionRow(id: 1, isSmart: false),
            preferenceRepository: preferenceRepository
        )

        await viewModel.updateSort(.rating)

        #expect(preferenceRepository.savedSortOptionKeys == ["user-1"])
    }

    @Test func headerCountsOnlyDownloadsOfThisSource() async {
        let localROMRepository = RecordingLocalROMRepository()
        localROMRepository.downloadedROMs = [makeDownloadedROM(id: 1), makeDownloadedROM(id: 2), makeDownloadedROM(id: 9)]
        let viewModel = makeCollectionViewModel(
            row: makeCollectionRow(id: 1, isSmart: false, romIds: [1, 5, 9]),
            localROMRepository: localROMRepository
        )

        await viewModel.load()

        #expect(viewModel.downloadedCountInSource == 2)
    }

    @Test func headerCountsOnlyDownloadsOfThisPlatform() async {
        let localROMRepository = RecordingLocalROMRepository()
        let otherPlatform = DownloadedROM(
            id: 7, name: "Rom 7", platformName: "GBA", platformSlug: "gba", downloadedAt: Date(),
            totalSizeBytes: 0, localDirectory: "gba/rom-7", files: [], urlCover: nil
        )
        localROMRepository.downloadedROMs = [makeDownloadedROM(id: 1), otherPlatform]
        let viewModel = TVLibraryGridViewModel(
            source: .platform(makePlatform()),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: FakePaginatedRomsRepository()),
            localROMRepository: localROMRepository,
            sortFilterPreferenceRepository: FakeSortFilterPreferenceRepository()
        )

        await viewModel.load()

        #expect(viewModel.downloadedCountInSource == 1)
    }

    @Test func aCollectionCachesItsLoadedGames() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 3
        let cache = InMemoryCollectionsCache()
        let viewModel = makeCollectionViewModel(row: makeCollectionRow(id: 1, isSmart: false), repository: repository, cache: cache)

        await viewModel.load()

        #expect(cache.storedRoms["user-1"]?.map(\.id) == [0, 1, 2])
    }

    @Test func aFavouritesOnlyListIsNotCached() async {
        let repository = FakePaginatedRomsRepository()
        repository.totalRoms = 3
        let preferenceRepository = FakeSortFilterPreferenceRepository()
        preferenceRepository.filterOptionsByKey["user-1"] = TVLibraryFilterOptions(favouritesOnly: true)
        let cache = InMemoryCollectionsCache()
        let viewModel = makeCollectionViewModel(
            row: makeCollectionRow(id: 1, isSmart: false),
            repository: repository,
            preferenceRepository: preferenceRepository,
            cache: cache
        )

        await viewModel.load()

        #expect(cache.storedRoms.isEmpty)
    }

    @Test func offlineACollectionShowsItsCachedGamesAndTheOnesOnThisAppleTV() async {
        let repository = FakePaginatedRomsRepository()
        repository.errorAtOffset = 0
        let cache = InMemoryCollectionsCache()
        cache.storedRoms["user-1"] = [CachedCollectionRom(rom: Rom(id: 5, name: "Worm!", platformId: 1))]
        let localROMRepository = RecordingLocalROMRepository()
        localROMRepository.downloadedROMs = [makeDownloadedROM(id: 1), makeDownloadedROM(id: 99)]
        let viewModel = makeCollectionViewModel(
            row: makeCollectionRow(id: 1, isSmart: false, romIds: [1, 5]),
            repository: repository,
            localROMRepository: localROMRepository,
            cache: cache
        )

        await viewModel.load()

        #expect(viewModel.isOffline)
        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.roms.map(\.id) == [5, 1])
        #expect(viewModel.downloadedRomIds.contains(1))
    }

    @Test func offlineWithNothingCachedShowsTheError() async {
        let repository = FakePaginatedRomsRepository()
        repository.errorAtOffset = 0
        let viewModel = makeCollectionViewModel(row: makeCollectionRow(id: 1, isSmart: false), repository: repository)

        await viewModel.load()

        #expect(viewModel.isOffline == false)
        #expect(viewModel.errorMessage != nil)
    }

    private func makeCollectionViewModel(
        row: TVCollectionRow,
        repository: FakePaginatedRomsRepository = FakePaginatedRomsRepository(),
        localROMRepository: RecordingLocalROMRepository = RecordingLocalROMRepository(),
        preferenceRepository: FakeSortFilterPreferenceRepository = FakeSortFilterPreferenceRepository(),
        cache: InMemoryCollectionsCache = InMemoryCollectionsCache()
    ) -> TVLibraryGridViewModel {
        TVLibraryGridViewModel(
            source: .collection(row),
            getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository),
            localROMRepository: localROMRepository,
            sortFilterPreferenceRepository: preferenceRepository,
            collectionsCache: cache
        )
    }

    private func makeCollectionRow(id: Int, isSmart: Bool, romIds: Set<Int> = [1]) -> TVCollectionRow {
        TVCollectionRow(
            collection: .fixture(id: id, name: "Couch", romIds: romIds, isSmart: isSmart),
            downloadedRomIds: [],
            resolver: CoverURLResolver(serverURL: nil)
        )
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
    private(set) var missingFilterRequests: [Bool?] = []
    private(set) var platformIdRequests: [Int?] = []
    private(set) var collectionIdRequests: [Int?] = []
    private(set) var smartCollectionIdRequests: [Int?] = []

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
        missingFilterRequests.append(filters.missing)
        platformIdRequests.append(platformId)
        collectionIdRequests.append(collectionId)
        smartCollectionIdRequests.append(filters.smartCollectionId)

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

/// In-memory `PTVLibrarySortFilterPreferenceRepository` double, also records every write so
/// tests can check which source key a choice was saved under.
private final class FakeSortFilterPreferenceRepository: PTVLibrarySortFilterPreferenceRepository {
    var sortOptionsByKey: [String: TVLibrarySortOption] = [:]
    var filterOptionsByKey: [String: TVLibraryFilterOptions] = [:]
    private(set) var savedSortOptionKeys: [String] = []
    private(set) var savedSortOptionValues: [TVLibrarySortOption] = []
    private(set) var savedFilterOptionKeys: [String] = []
    private(set) var savedFilterOptionValues: [TVLibraryFilterOptions] = []

    func sortOption(forKey key: String) -> TVLibrarySortOption {
        sortOptionsByKey[key] ?? .nameAscending
    }

    func setSortOption(_ option: TVLibrarySortOption, forKey key: String) {
        sortOptionsByKey[key] = option
        savedSortOptionKeys.append(key)
        savedSortOptionValues.append(option)
    }

    func filterOptions(forKey key: String) -> TVLibraryFilterOptions {
        filterOptionsByKey[key] ?? .none
    }

    func setFilterOptions(_ options: TVLibraryFilterOptions, forKey key: String) {
        filterOptionsByKey[key] = options
        savedFilterOptionKeys.append(key)
        savedFilterOptionValues.append(options)
    }
}
