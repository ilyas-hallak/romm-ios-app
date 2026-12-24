//
//  TVDownloadsViewModelTests.swift
//  rommTests
//
//  The Downloads tab: loading what is on disk, deleting, and playing,
//  including the re-download path when tvOS has purged a game's files.
//

import Testing
import Foundation
@testable import romm

@MainActor
struct TVDownloadsViewModelTests {

    @Test func loadFillsDownloadedROMsAndComputesTotalSize() async {
        let repository = FakeLocalROMRepositoryWithContent()
        repository.roms = [
            makeDownloadedROM(id: 1, name: "Chrono Trigger", sizeBytes: 4_000_000),
            makeDownloadedROM(id: 2, name: "Super Metroid", sizeBytes: 6_000_000)
        ]
        let viewModel = makeViewModel(
            repository: repository,
            queueHandling: FakeTVDownloadQueueHandling(),
            playbackHandler: FakeTVRomPlaybackHandling()
        )

        await viewModel.load()

        #expect(viewModel.downloadedROMs.count == 2)
        #expect(viewModel.totalSizeFormatted == ByteCountFormatter.string(fromByteCount: 10_000_000, countStyle: .file))
    }

    @Test func deleteRemovesTheRomAndCallsTheRepository() async {
        let repository = FakeLocalROMRepositoryWithContent()
        let queueHandling = FakeTVDownloadQueueHandling()
        let rom = makeDownloadedROM(id: 1, name: "Chrono Trigger")
        repository.roms = [rom]
        let viewModel = makeViewModel(
            repository: repository,
            queueHandling: queueHandling,
            playbackHandler: FakeTVRomPlaybackHandling()
        )
        await viewModel.load()

        viewModel.delete(rom)

        #expect(viewModel.downloadedROMs.isEmpty)
        #expect(repository.deletedROMIds == [1])
        #expect(queueHandling.removedRomIds == [1])
    }

    @Test func playWhenAlreadyPlayableStartsPlaybackImmediately() async {
        let repository = FakeLocalROMRepositoryWithContent()
        let rom = makeDownloadedROM(id: 1, name: "Chrono Trigger")
        repository.roms = [rom]

        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = true
        playbackHandler.makePlaybackResult = .success(makeTVPlayback(romId: 1))

        let queueHandling = FakeTVDownloadQueueHandling()
        let viewModel = makeViewModel(repository: repository, queueHandling: queueHandling, playbackHandler: playbackHandler)
        await viewModel.load()

        viewModel.play(rom)

        // Playback is built in a task since makePlayback became async.
        #expect(await waitUntil(timeout: .seconds(2)) { viewModel.activePlayback != nil })
        #expect(viewModel.activePlayback?.romId == 1)
        #expect(queueHandling.enqueuedRomIds.isEmpty)
    }

    @Test func playWhenFileWasRemovedReDownloadsAndThenPlays() async {
        let repository = FakeLocalROMRepositoryWithContent()
        let rom = makeDownloadedROM(id: 1, name: "Chrono Trigger")
        repository.roms = [rom]

        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        playbackHandler.isDownloadedResult = false
        playbackHandler.makePlaybackResult = .success(makeTVPlayback(romId: 1))

        let queueHandling = FakeTVDownloadQueueHandling()
        // Simulates the download finishing: once it has been queued, the
        // playback handler would see the file on disk again and report that
        // a core can play it.
        queueHandling.onEnqueue = { [weak playbackHandler] _ in
            playbackHandler?.canPlayResult = true
        }

        let viewModel = makeViewModel(repository: repository, queueHandling: queueHandling, playbackHandler: playbackHandler)
        await viewModel.load()

        viewModel.play(rom)

        let becamePlayable = await waitUntil(timeout: .seconds(3)) {
            viewModel.activePlayback != nil
        }

        #expect(becamePlayable)
        #expect(queueHandling.enqueuedRomIds == [1])
        #expect(viewModel.activePlayback?.romId == 1)
        #expect(viewModel.isRedownloading(romId: 1) == false)
    }

    @Test func playWhenNoCoreExistsSetsAnErrorAndDoesNotEnqueue() async {
        let repository = FakeLocalROMRepositoryWithContent()
        let rom = makeDownloadedROM(id: 1, name: "Chrono Trigger")
        repository.roms = [rom]

        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        playbackHandler.isDownloadedResult = true
        playbackHandler.hasCoreResult = false

        let queueHandling = FakeTVDownloadQueueHandling()
        let viewModel = makeViewModel(repository: repository, queueHandling: queueHandling, playbackHandler: playbackHandler)
        await viewModel.load()

        viewModel.play(rom)

        // Surfaced through the redownload overlay, not the generic error text.
        let gotFailure = await waitUntil(timeout: .seconds(2)) { viewModel.redownloadFailureMessage != nil }
        #expect(gotFailure)
        #expect(viewModel.activePlayback == nil)
        #expect(queueHandling.enqueuedRomIds.isEmpty)

        viewModel.dismissRedownloadFailure()
        #expect(viewModel.redownloadFailureMessage == nil)
        #expect(viewModel.redownloadingROM == nil)
    }

    @Test func cancellingARedownloadStopsTheQueueEntry() async {
        let repository = FakeLocalROMRepositoryWithContent()
        let rom = makeDownloadedROM(id: 1, name: "Chrono Trigger")
        repository.roms = [rom]

        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false

        let queueHandling = FakeTVDownloadQueueHandling()
        let viewModel = makeViewModel(repository: repository, queueHandling: queueHandling, playbackHandler: playbackHandler)
        await viewModel.load()

        viewModel.play(rom)
        _ = await waitUntil(timeout: .seconds(2)) { viewModel.isRedownloading(romId: 1) }

        viewModel.cancelRedownload()
        queueHandling.statusByRomId[1] = .cancelled

        #expect(await waitUntil(timeout: .seconds(2)) { queueHandling.cancelledRomIds == [1] })
    }

    @Test func toggleFavouriteCallsTheUseCaseAndUpdatesTheBadge() async {
        let repository = FakeLocalROMRepositoryWithContent()
        let rom = makeDownloadedROM(id: 1, name: "Chrono Trigger")
        repository.roms = [rom]
        let romsRepository = FakeDownloadsFavoriteRomsRepository()
        let viewModel = makeViewModel(
            repository: repository,
            queueHandling: FakeTVDownloadQueueHandling(),
            playbackHandler: FakeTVRomPlaybackHandling(),
            romsRepository: romsRepository
        )
        await viewModel.load()
        #expect(viewModel.isFavourite(rom) == false)

        viewModel.toggleFavourite(for: rom)

        let becameFavourite = await waitUntil(timeout: .seconds(2)) { viewModel.isFavourite(rom) }
        #expect(becameFavourite)
        #expect(romsRepository.toggledRomIds == [1])
    }

    @Test func latestLocalStateIsNilWhenTheDeviceHasNoSaveState() async {
        let repository = FakeLocalROMRepositoryWithContent()
        let rom = makeDownloadedROM(id: 1, name: "Chrono Trigger")
        repository.roms = [rom]
        let viewModel = makeViewModel(
            repository: repository,
            queueHandling: FakeTVDownloadQueueHandling(),
            playbackHandler: FakeTVRomPlaybackHandling()
        )

        #expect(viewModel.latestLocalState(for: rom) == nil)
    }

    @Test func latestLocalStateReturnsTheNewestLocalSlot() async throws {
        let repository = FakeLocalROMRepositoryWithContent()
        let rom = makeDownloadedROM(id: 1, name: "Chrono Trigger")
        repository.roms = [rom]
        let saveStore = Self.makeSaveStore()
        try saveStore.writeState(romId: 1, slot: 0, data: Data([0x01]))
        let viewModel = makeViewModel(
            repository: repository,
            queueHandling: FakeTVDownloadQueueHandling(),
            playbackHandler: FakeTVRomPlaybackHandling(),
            saveStore: saveStore
        )

        let state = viewModel.latestLocalState(for: rom)

        #expect(state?.slot == 0)
        #expect(state?.isSelectable == true)
    }

    @Test func playOrContinueResumesFromTheLocalStateWhenOneExists() async throws {
        let repository = FakeLocalROMRepositoryWithContent()
        let rom = makeDownloadedROM(id: 1, name: "Chrono Trigger")
        repository.roms = [rom]
        let saveStore = Self.makeSaveStore()
        try saveStore.writeState(romId: 1, slot: 2, data: Data([0x01]))

        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = true
        playbackHandler.makePlaybackResult = .success(makeTVPlayback(romId: 1))

        let viewModel = makeViewModel(
            repository: repository,
            queueHandling: FakeTVDownloadQueueHandling(),
            playbackHandler: playbackHandler,
            saveStore: saveStore
        )
        await viewModel.load()

        viewModel.playOrContinue(rom)

        #expect(await waitUntil(timeout: .seconds(2)) { viewModel.activePlayback != nil })
        #expect(playbackHandler.lastResumeSlot == 2)
    }

    @Test func playOrContinueStartsFreshWhenThereIsNoLocalState() async {
        let repository = FakeLocalROMRepositoryWithContent()
        let rom = makeDownloadedROM(id: 1, name: "Chrono Trigger")
        repository.roms = [rom]

        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = true
        playbackHandler.makePlaybackResult = .success(makeTVPlayback(romId: 1))

        let viewModel = makeViewModel(
            repository: repository,
            queueHandling: FakeTVDownloadQueueHandling(),
            playbackHandler: playbackHandler
        )
        await viewModel.load()

        viewModel.playOrContinue(rom)

        #expect(await waitUntil(timeout: .seconds(2)) { viewModel.activePlayback != nil })
        #expect(playbackHandler.lastResumeSlot == nil)
    }

    // MARK: - Helpers

    private func makeViewModel(
        repository: PLocalROMRepository,
        queueHandling: TVDownloadQueueHandling,
        playbackHandler: TVRomPlaybackHandling,
        romsRepository: PRomsRepository? = nil,
        saveStore: PSaveStore? = nil
    ) -> TVDownloadsViewModel {
        let romsRepository = romsRepository ?? FakeDownloadsFavoriteRomsRepository()
        return TVDownloadsViewModel(
            localROMRepository: repository,
            downloadQueueManager: queueHandling,
            localDeviceManager: LocalDeviceManager.shared,
            playbackHandler: playbackHandler,
            gameReadyCoordinator: TVGameReadyCoordinator(
                downloadQueueManager: queueHandling,
                playbackHandler: playbackHandler
            ),
            toggleRomFavoriteUseCase: ToggleRomFavoriteUseCase(romsRepository: romsRepository),
            favoriteStatusStore: TVFavoriteStatusStore(),
            getLastSyncUseCase: FakeGetLastSyncUseCase(),
            gameDataLoader: Self.makeGameDataLoader(saveStore: saveStore ?? Self.makeSaveStore())
        )
    }

    private static func makeSaveStore() -> LocalSaveStoreRepository {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TVDownloadsViewModelTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return LocalSaveStoreRepository(rootDirectory: dir)
    }

    /// Only `localStatesOnly` is exercised by these tests, so every other
    /// collaborator is a stub that is never called.
    private static func makeGameDataLoader(saveStore: PSaveStore) -> TVGameDataLoader {
        TVGameDataLoader(
            listStatesUseCase: FakeDownloadsListStatesUseCase(),
            listSavesUseCase: FakeDownloadsListSavesUseCase(),
            stateSyncCoordinator: FakeDownloadsStateSyncCoordinator(),
            saveStore: saveStore,
            coverURLResolver: CoverURLResolver(serverURL: "https://romm.example.com")
        )
    }

    private func makeDownloadedROM(id: Int, name: String, sizeBytes: Int64 = 1_000_000) -> DownloadedROM {
        DownloadedROM(
            id: id,
            name: name,
            platformName: "SNES",
            platformSlug: "snes",
            downloadedAt: Date(),
            totalSizeBytes: sizeBytes,
            localDirectory: "SNES/\(name)",
            files: [DownloadedROMFile(fileName: "\(name).sfc", fileSizeBytes: sizeBytes)],
            urlCover: nil
        )
    }

    private func makeTVPlayback(romId: Int) -> TVPlayback {
        TVPlayback(
            romFileURL: FileManager.default.temporaryDirectory.appendingPathComponent("rom-\(romId)"),
            romId: romId,
            core: .snes9x,
            resumeSlot: nil,
            cloudSync: nil,
            sharesStatesWithIPhone: false,
            controllerProfilePreference: nil
        )
    }

    /// Polls `condition` until it is true or `timeout` elapses, used instead of
    /// a fixed sleep to wait on the view model's background re-download task.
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

private final class FakeLocalROMRepositoryWithContent: PLocalROMRepository, @unchecked Sendable {
    let romsBaseURL = FileManager.default.temporaryDirectory
    var roms: [DownloadedROM] = []
    private(set) var deletedROMIds: [Int] = []

    func getAllDownloadedROMs() throws -> [DownloadedROM] { roms }

    func getDownloadedROMsByPlatform() throws -> [String: [DownloadedROM]] {
        Dictionary(grouping: roms, by: \.platformName)
    }

    func getDownloadedROM(byId id: Int) throws -> DownloadedROM? {
        roms.first { $0.id == id }
    }

    func saveDownloadedROM(_ rom: DownloadedROM) throws {
        roms.removeAll { $0.id == rom.id }
        roms.append(rom)
    }

    func deleteDownloadedROM(_ rom: DownloadedROM) throws {
        deletedROMIds.append(rom.id)
        roms.removeAll { $0.id == rom.id }
    }

    func getTotalDownloadedSize() throws -> Int64 {
        roms.reduce(0) { $0 + $1.totalSizeBytes }
    }

    func getDownloadedROMsCount() throws -> Int { roms.count }
}

private final class FakeGetLastSyncUseCase: PGetLastSyncUseCase {
    func execute(romId: Int) -> SyncMetadata? { nil }
}

private final class FakeDownloadsListStatesUseCase: PListServerStatesUseCase {
    func execute(romId: Int) async throws -> [StateSchema] { [] }
}

private final class FakeDownloadsListSavesUseCase: PListServerSavesUseCase {
    func execute(romId: Int) async throws -> [SaveSchema] { [] }
}

/// Only `TVGameDataLoader.localStatesOnly` is exercised through these tests,
/// which never touches the sync coordinator, so every method here is unused.
private final class FakeDownloadsStateSyncCoordinator: PStateSyncCoordinator {
    func syncStates(romId: Int, mode: StateSyncCoordinator.Mode, scope: StateCoreScope?) async -> [StateSyncCoordinator.SlotOutcome] {
        fatalError("not used in these tests")
    }
    func syncSlot(romId: Int, slot: Int, scope: StateCoreScope) async -> StateSyncCoordinator.SlotOutcome {
        fatalError("not used in these tests")
    }
    func statusSummary(romId: Int, scope: StateCoreScope?) async -> StateSyncCoordinator.StateSyncStatus {
        fatalError("not used in these tests")
    }
}

private final class FakeDownloadsFavoriteRomsRepository: PRomsRepository, @unchecked Sendable {
    private(set) var toggledRomIds: [Int] = []

    func toggleRomFavorite(romId: Int, isFavorite: Bool) async throws { toggledRomIds.append(romId) }
    func isRomFavorite(romId: Int) async throws -> Bool { false }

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
        fatalError("not used in these tests")
    }
    func getRoms(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, char: String?, orderBy: String?, orderDir: String?, collectionId: Int?) async throws -> PaginatedRomsResponse {
        fatalError("not used in these tests")
    }
    func getRomDetails(id: Int) async throws -> RomDetails { fatalError("not used in these tests") }
    func getRoms(byIds romIds: [Int]) async throws -> [Rom] { fatalError("not used in these tests") }
    func updateLastPlayed(romId: Int) async throws { fatalError("not used in these tests") }
    func searchRoms(query: String) async throws -> [Rom] { fatalError("not used in these tests") }
    func searchRomsLegacy(query: String) async throws -> [Rom] { fatalError("not used in these tests") }
    func getRecommendations(limit: Int) async throws -> [Recommendation] { fatalError("not used in these tests") }
}
