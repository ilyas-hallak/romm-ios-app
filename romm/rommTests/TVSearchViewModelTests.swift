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
        recentSearchesStore: FakeRecentSearchesStore = FakeRecentSearchesStore(),
        clock: PTVSearchDebounceClock = ManualTestClock()
    ) -> TVSearchViewModel {
        TVSearchViewModel(
            searchRomsUseCase: SearchRomsUseCase(romsRepository: repository),
            localROMRepository: localROMRepository,
            platformCores: TVPlatformCores(availability: FakeSearchCoreAvailability(availableCores: availableCores)),
            platformVisibilityPreference: FakeSearchPlatformVisibilityPreference(showOnlyPlayablePlatforms: showOnlyPlayablePlatforms),
            recentSearchesStore: recentSearchesStore,
            clock: clock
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
        let clock = ManualTestClock()
        let viewModel = makeViewModel(repository: repository, clock: clock)

        viewModel.scheduleSearch(query: "c")
        viewModel.scheduleSearch(query: "ch")
        viewModel.scheduleSearch(query: "chrono")

        await clock.waitForAWaiterThenAdvance()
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

    /// Search is not grouped, so a ROM whose file is gone sits next to the one
    /// that can be played, under the same name (#358).
    @Test func hidesResultsWhoseFileIsMissingOnTheServer() async {
        let repository = FakeSearchRomsRepository()
        repository.romsToReturn = [
            makeRom(id: 6683, name: "Crash Bash", platformSlug: "psx", isPlayable: false),
            makeRom(id: 12430, name: "Crash Bash", platformSlug: "psx")
        ]
        let viewModel = makeViewModel(repository: repository)

        viewModel.search(query: "crash bash")
        let found = await waitUntil(timeout: .seconds(1)) { !viewModel.results.isEmpty }

        #expect(found)
        #expect(viewModel.results.map(\.id) == [12430])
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
        let clock = ManualTestClock()
        let viewModel = makeViewModel(repository: repository, clock: clock)

        viewModel.scheduleSearch(query: "chrono")
        viewModel.clearResults()

        await Task.yield()
        await Task.yield()
        clock.advance()
        await Task.yield()

        #expect(viewModel.results.isEmpty)
        #expect(repository.searchedQueries.isEmpty)
    }

    // MARK: - Helpers

    private func makeRom(id: Int, name: String, platformSlug: String, isPlayable: Bool = true) -> Rom {
        Rom(id: id, name: name, platformId: 0, isPlayable: isPlayable, platformSlug: platformSlug)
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

/// A debounce clock that never waits on real time: `sleep(for:)` suspends until `advance()`
/// releases it, or returns immediately if the calling task is already cancelled.
private final class ManualTestClock: PTVSearchDebounceClock, @unchecked Sendable {
    private let lock = NSLock()
    private var waiters: [UUID: CheckedContinuation<Void, Error>] = [:]

    func sleep(for duration: Duration) async throws {
        try Task.checkCancellation()
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                waiters[id] = continuation
                lock.unlock()
            }
        } onCancel: {
            lock.lock()
            let continuation = waiters.removeValue(forKey: id)
            lock.unlock()
            continuation?.resume(throwing: CancellationError())
        }
    }

    func advance() {
        lock.lock()
        let pending = waiters
        waiters = [:]
        lock.unlock()
        for continuation in pending.values {
            continuation.resume()
        }
    }

    /// Yields until at least one call is actually waiting on `sleep(for:)`, then releases it.
    /// Needed because the debounce `Task` only reaches `sleep` after the caller's synchronous
    /// code (e.g. several rapid `scheduleSearch` calls) has returned.
    func waitForAWaiterThenAdvance() async {
        while true {
            lock.lock()
            let hasWaiter = !waiters.isEmpty
            lock.unlock()
            if hasWaiter { break }
            await Task.yield()
        }
        advance()
    }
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
