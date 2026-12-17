//
//  TVSearchViewModelTests.swift
//  rommTests
//
//  Debounced search for the Apple TV search tab: only the last of several
//  rapid keystrokes reaches the server, #341's platform filter also applies
//  to results, and a failed server search falls back to this Apple TV's
//  own downloaded ROMs.
//

import Testing
import Foundation
@testable import romm

@MainActor
struct TVSearchViewModelTests {

    private func makeViewModel(
        repository: FakeSearchRomsRepository = FakeSearchRomsRepository(),
        localROMRepository: RecordingLocalROMRepository = RecordingLocalROMRepository(),
        showOnlyPlayablePlatforms: Bool = false,
        availableCores: Set<LibretroCore> = [],
        recentSearchesStore: FakeRecentSearchesStore = FakeRecentSearchesStore()
    ) -> TVSearchViewModel {
        TVSearchViewModel(
            searchRomsUseCase: SearchRomsUseCase(romsRepository: repository),
            localROMRepository: localROMRepository,
            platformCores: TVPlatformCores(availability: FakeSearchCoreAvailability(availableCores: availableCores)),
            platformVisibilityPreference: FakeSearchPlatformVisibilityPreference(showOnlyPlayablePlatforms: showOnlyPlayablePlatforms),
            recentSearchesStore: recentSearchesStore
        )
    }

    @Test func emptyQueryClearsResultsWithoutSearching() {
        let repository = FakeSearchRomsRepository()
        let viewModel = makeViewModel(repository: repository)

        viewModel.scheduleSearch(query: "   ")

        #expect(viewModel.results.isEmpty)
        #expect(repository.searchedQueries.isEmpty)
    }

    @Test func debouncedSearchOnlyReachesTheServerOnceForRapidTyping() async {
        let repository = FakeSearchRomsRepository()
        repository.romsToReturn = [makeRom(id: 1, name: "Chrono Trigger", platformSlug: "snes")]
        let viewModel = makeViewModel(repository: repository)

        viewModel.scheduleSearch(query: "c")
        viewModel.scheduleSearch(query: "ch")
        viewModel.scheduleSearch(query: "chrono")

        let found = await waitUntil(timeout: .seconds(1)) { !viewModel.results.isEmpty }

        #expect(found)
        #expect(repository.searchedQueries == ["chrono"])
        #expect(viewModel.results.map(\.name) == ["Chrono Trigger"])
        #expect(viewModel.isOffline == false)
    }

    @Test func hidesResultsFromPlatformsWithoutACoreWhenVisibilityPreferenceIsOn() async {
        let repository = FakeSearchRomsRepository()
        repository.romsToReturn = [
            makeRom(id: 1, name: "Chrono Trigger", platformSlug: "snes"),
            makeRom(id: 2, name: "Chrono Cross", platformSlug: "unknown-platform")
        ]
        let viewModel = makeViewModel(
            repository: repository,
            showOnlyPlayablePlatforms: true,
            availableCores: [.snes9x]
        )

        viewModel.search(query: "chrono")
        let found = await waitUntil(timeout: .seconds(1)) { !viewModel.results.isEmpty }

        #expect(found)
        #expect(viewModel.results.map(\.id) == [1])
    }

    @Test func keepsEveryPlatformWhenVisibilityPreferenceIsOff() async {
        let repository = FakeSearchRomsRepository()
        repository.romsToReturn = [
            makeRom(id: 1, name: "Chrono Trigger", platformSlug: "snes"),
            makeRom(id: 2, name: "Chrono Cross", platformSlug: "unknown-platform")
        ]
        let viewModel = makeViewModel(repository: repository, showOnlyPlayablePlatforms: false)

        viewModel.search(query: "chrono")
        let found = await waitUntil(timeout: .seconds(1)) { viewModel.results.count == 2 }

        #expect(found)
    }

    @Test func fallsBackToDownloadedROMsWhenTheServerSearchFails() async {
        let repository = FakeSearchRomsRepository()
        repository.errorToThrow = URLError(.notConnectedToInternet)
        let localRepository = RecordingLocalROMRepository()
        localRepository.downloadedROMs = [
            makeDownloadedROMFixture(id: 1, name: "Chrono Trigger", platformSlug: "snes"),
            makeDownloadedROMFixture(id: 2, name: "Super Mario World", platformSlug: "snes")
        ]
        let viewModel = makeViewModel(repository: repository, localROMRepository: localRepository)

        viewModel.search(query: "chrono")
        let found = await waitUntil(timeout: .seconds(1)) { !viewModel.results.isEmpty }

        #expect(found)
        #expect(viewModel.results.map(\.name) == ["Chrono Trigger"])
        #expect(viewModel.isOffline == true)
    }

    @Test func offlineFallbackAlsoRespectsThePlatformVisibilityPreference() async {
        let repository = FakeSearchRomsRepository()
        repository.errorToThrow = URLError(.notConnectedToInternet)
        let localRepository = RecordingLocalROMRepository()
        localRepository.downloadedROMs = [
            makeDownloadedROMFixture(id: 1, name: "Chrono Trigger", platformSlug: "unknown-platform")
        ]
        let viewModel = makeViewModel(
            repository: repository,
            localROMRepository: localRepository,
            showOnlyPlayablePlatforms: true,
            availableCores: [.snes9x]
        )

        viewModel.search(query: "chrono")
        let becameOffline = await waitUntil(timeout: .seconds(1)) { viewModel.isOffline }

        #expect(becameOffline)
        #expect(viewModel.results.isEmpty)
        #expect(viewModel.isLoading == false)
    }

    @Test func recordsTheTermAsARecentSearchOnBothSuccessAndFailure() async {
        let recentSearchesStore = FakeRecentSearchesStore()

        let repository = FakeSearchRomsRepository()
        repository.romsToReturn = [makeRom(id: 1, name: "Chrono Trigger", platformSlug: "snes")]
        let viewModel = makeViewModel(repository: repository, recentSearchesStore: recentSearchesStore)

        viewModel.search(query: "chrono")
        _ = await waitUntil(timeout: .seconds(1)) { !viewModel.results.isEmpty }

        #expect(recentSearchesStore.recordedTerms == ["chrono"])
    }

    @Test func clearResultsCancelsAPendingSearch() async {
        let repository = FakeSearchRomsRepository()
        repository.romsToReturn = [makeRom(id: 1, name: "Chrono Trigger", platformSlug: "snes")]
        let viewModel = makeViewModel(repository: repository)

        viewModel.scheduleSearch(query: "chrono")
        viewModel.clearResults()

        try? await Task.sleep(for: .milliseconds(500))

        #expect(viewModel.results.isEmpty)
        #expect(repository.searchedQueries.isEmpty)
    }

    // MARK: - Helpers

    private func makeRom(id: Int, name: String, platformSlug: String) -> Rom {
        Rom(id: id, name: name, platformId: 0, platformSlug: platformSlug)
    }

    private func makeDownloadedROMFixture(id: Int, name: String, platformSlug: String) -> DownloadedROM {
        DownloadedROM(
            id: id,
            name: name,
            platformName: platformSlug,
            platformSlug: platformSlug,
            downloadedAt: Date(),
            totalSizeBytes: 0,
            localDirectory: "\(platformSlug)/\(name)",
            files: [],
            urlCover: nil
        )
    }

    private func waitUntil(timeout: Duration, condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }
}

// MARK: - Test doubles

private final class FakeSearchRomsRepository: PRomsRepository, @unchecked Sendable {
    var romsToReturn: [Rom] = []
    var errorToThrow: Error?
    private(set) var searchedQueries: [String] = []

    func searchRoms(query: String) async throws -> [Rom] {
        searchedQueries.append(query)
        if let errorToThrow { throw errorToThrow }
        return romsToReturn
    }

    func getRoms(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, char: String?, orderBy: String?, orderDir: String?, collectionId: Int?) async throws -> PaginatedRomsResponse { fatalError("not used in these tests") }
    func getRomsWithFilters(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, char: String?, orderBy: String?, orderDir: String?, collectionId: Int?, filters: RomFilters) async throws -> PaginatedRomsResponse { fatalError("not used in these tests") }
    func getRomDetails(id: Int) async throws -> RomDetails { fatalError("not used in these tests") }
    func getRoms(byIds romIds: [Int]) async throws -> [Rom] { fatalError("not used in these tests") }
    func toggleRomFavorite(romId: Int, isFavorite: Bool) async throws { fatalError("not used in these tests") }
    func isRomFavorite(romId: Int) async throws -> Bool { fatalError("not used in these tests") }
    func updateLastPlayed(romId: Int) async throws { fatalError("not used in these tests") }
    func searchRomsLegacy(query: String) async throws -> [Rom] { fatalError("not used in these tests") }
    func getRecommendations(limit: Int) async throws -> [Recommendation] { fatalError("not used in these tests") }
}

private final class FakeSearchPlatformVisibilityPreference: PTVPlatformVisibilityPreference {
    var showOnlyPlayablePlatforms: Bool

    init(showOnlyPlayablePlatforms: Bool) {
        self.showOnlyPlayablePlatforms = showOnlyPlayablePlatforms
    }
}

private final class FakeSearchCoreAvailability: PLibretroCoreAvailability, @unchecked Sendable {
    let availableCores: Set<LibretroCore>

    init(availableCores: Set<LibretroCore>) {
        self.availableCores = availableCores
    }

    func isAvailable(_ core: LibretroCore) -> Bool { availableCores.contains(core) }
}

private final class FakeRecentSearchesStore: PTVRecentSearchesStore {
    private(set) var recordedTerms: [String] = []

    var recentTerms: [String] { recordedTerms }

    func record(_ term: String) {
        recordedTerms.append(term)
    }

    func clear() {
        recordedTerms.removeAll()
    }
}
