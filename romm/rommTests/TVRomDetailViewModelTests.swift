//
//  TVRomDetailViewModelTests.swift
//  rommTests
//
//  The Download action of the Apple TV detail screen: a ROM whose file is
//  gone from the server is not offered for download, and a failed download
//  says why.
//

import Testing
import Foundation
@testable import romm

@MainActor
struct TVRomDetailViewModelTests {

    @Test func doesNotPlayARomWhoseFileIsMissingFromTheServer() async {
        let queue = FakeDetailDownloadQueue()
        let viewModel = makeViewModel(details: makeDetails(isMissingFromServer: true), queue: queue)
        await viewModel.load()

        viewModel.play()

        #expect(viewModel.isMissingFromServer)
        #expect(queue.enqueuedRomIds.isEmpty)
    }

    @Test func playingARomWhoseFileIsOnTheServerRedownloadsIt() async {
        let queue = FakeDetailDownloadQueue()
        let viewModel = makeViewModel(details: makeDetails(isMissingFromServer: false), queue: queue)
        await viewModel.load()

        viewModel.play()

        let enqueued = await waitUntil(timeout: .seconds(2)) { queue.enqueuedRomIds == [Self.romId] }
        #expect(enqueued)
        #expect(!viewModel.isMissingFromServer)
    }

    @Test func streamsAGameFromTheServer() async {
        let rom = Rom(id: Self.romId, name: "Game", platformId: 1, platformSlug: "ps2")
        let offer = TVStreamingOffer.fake(streaming: ["ps2"])
        let viewModel = makeViewModel(
            rom: rom, details: makeDetails(isMissingFromServer: false), queue: FakeDetailDownloadQueue(),
            streamingOffer: offer
        )
        viewModel.stream()
        #expect(viewModel.activeStream == nil)
        await viewModel.loadStreamingOffer()
        viewModel.stream()
        #expect(viewModel.activeStream?.romId == Self.romId)
        #expect(offer.isStreamOpen)
        viewModel.activeStream = nil
        #expect(!offer.isStreamOpen)
    }

    @Test func doesNotStreamAGameWhoseFileIsMissingFromTheServer() async {
        let rom = Rom(id: Self.romId, name: "Game", platformId: 1, platformSlug: "ps2")
        let viewModel = makeViewModel(
            rom: rom, details: makeDetails(isMissingFromServer: true), queue: FakeDetailDownloadQueue(),
            streamingOffer: .fake(streaming: ["ps2"])
        )
        await viewModel.load()
        await viewModel.loadStreamingOffer()
        #expect(viewModel.streamPlacement == nil)
    }

    @Test func reportsWhyTheDownloadFailed() {
        let queue = FakeDetailDownloadQueue()
        queue.statusByRomId[Self.romId] = .failed("ROM 6684 has no file to download")
        let viewModel = makeViewModel(details: makeDetails(isMissingFromServer: false), queue: queue)

        #expect(viewModel.downloadFailureMessage == "ROM 6684 has no file to download")
    }

    @Test func reportsNoFailureWhileDownloading() {
        let queue = FakeDetailDownloadQueue()
        queue.statusByRomId[Self.romId] = .downloading(progress: 0.4)
        let viewModel = makeViewModel(details: makeDetails(isMissingFromServer: false), queue: queue)

        #expect(viewModel.downloadFailureMessage == nil)
    }

    @Test func toggleFavouriteCallsTheUseCaseAndFlipsTheStatus() async {
        let queue = FakeDetailDownloadQueue()
        let romsRepository = FakeDetailRomsRepository(details: makeDetails(isMissingFromServer: false))
        let viewModel = makeViewModel(details: romsRepository.details, queue: queue, romsRepository: romsRepository)
        #expect(viewModel.isFavourite == false)

        viewModel.toggleFavourite()

        let becameFavourite = await waitUntil(timeout: .seconds(2)) { viewModel.isFavourite }
        #expect(becameFavourite)
        #expect(romsRepository.toggledRomIds == [Self.romId])
    }

    @Test func deleteActionIsHiddenWhenTheRomIsNotOnThisAppleTV() async {
        let queue = FakeDetailDownloadQueue()
        let viewModel = makeViewModel(details: makeDetails(isMissingFromServer: false), queue: queue)
        await viewModel.load()

        #expect(!viewModel.actions.contains { if case .delete = $0 { true } else { false } })
    }

    @Test func actionsNeverOfferToggleFavouriteAnymore() async {
        let queue = FakeDetailDownloadQueue()
        let playbackHandler = FakeDetailPlaybackHandler()
        playbackHandler.isDownloadedResult = true
        let viewModel = makeViewModel(
            details: makeDetails(isMissingFromServer: false),
            queue: queue,
            playbackHandler: playbackHandler
        )
        await viewModel.load()

        #expect(!viewModel.actions.contains { if case .toggleFavourite = $0 { true } else { false } })
    }

    @Test func deleteActionIsOfferedWhileTheRomIsDownloaded() async {
        let queue = FakeDetailDownloadQueue()
        let playbackHandler = FakeDetailPlaybackHandler()
        playbackHandler.isDownloadedResult = true
        let viewModel = makeViewModel(
            details: makeDetails(isMissingFromServer: false),
            queue: queue,
            playbackHandler: playbackHandler
        )
        await viewModel.load()

        #expect(viewModel.actions.contains { if case .delete = $0 { true } else { false } })
    }

    @Test func loadGameDataPopulatesStatesAndSaves() async {
        let queue = FakeDetailDownloadQueue()
        let statesRepository = FakeDetailStatesRepository()
        statesRepository.states = [makeStateSchema(id: 1, fileName: "slot0.state", updatedAt: Date())]
        let savesRepository = FakeDetailSavesRepository()
        savesRepository.saves = [makeSaveSchema(id: 1, updatedAt: Date())]
        let viewModel = makeViewModel(
            details: makeDetails(isMissingFromServer: false),
            queue: queue,
            statesRepository: statesRepository,
            savesRepository: savesRepository
        )

        await viewModel.loadGameData()

        #expect(viewModel.stateEntries.count == 1)
        #expect(viewModel.saveEntries.count == 1)
        #expect(!viewModel.isGameDataOffline)
    }

    @Test func playFromStateIgnoresAnEntryNoCoreOnThisDeviceCanLoad() async {
        let queue = FakeDetailDownloadQueue()
        let playbackHandler = FakeDetailPlaybackHandler()
        playbackHandler.stateScopeResult = .deltaCore
        let viewModel = makeViewModel(details: makeDetails(isMissingFromServer: false), queue: queue, playbackHandler: playbackHandler)
        let unselectable = TVStateEntry(id: 1, slot: nil, updatedAt: Date(), screenshotURLString: nil, isLocal: false)

        viewModel.playFromState(unselectable)

        try? await Task.sleep(for: .milliseconds(50))
        #expect(viewModel.activePlayback == nil)
    }

    @Test func playFromStateResumesFromTheEntrysLocalSlot() async {
        let queue = FakeDetailDownloadQueue()
        let playbackHandler = FakeDetailPlaybackHandler()
        playbackHandler.canPlayResult = true
        playbackHandler.stateScopeResult = .deltaCore
        playbackHandler.makePlaybackResult = .success(makeTVPlayback(romId: Self.romId))
        let viewModel = makeViewModel(details: makeDetails(isMissingFromServer: false), queue: queue, playbackHandler: playbackHandler)
        let localEntry = TVStateEntry(id: 1, slot: 3, updatedAt: Date(), screenshotURLString: nil, isLocal: true)

        viewModel.playFromState(localEntry)

        let started = await waitUntil(timeout: .seconds(2)) { playbackHandler.lastResumeSlot != nil }
        #expect(started)
        #expect(playbackHandler.lastResumeSlot == 3)
        #expect(viewModel.activePlayback != nil)
    }

    @Test func deleteFromThisAppleTVRemovesTheRomAndClearsTheDownloadedBadge() {
        let queue = FakeDetailDownloadQueue()
        let localROMRepository = FakeDetailLocalROMRepository()
        localROMRepository.roms = [
            DownloadedROM(
                id: Self.romId,
                name: "Crash Team Racing",
                platformName: "PlayStation",
                platformSlug: "ps",
                downloadedAt: Date(),
                totalSizeBytes: 1_000_000,
                localDirectory: "PlayStation/Crash Team Racing",
                files: [],
                urlCover: nil
            )
        ]
        let viewModel = makeViewModel(
            details: makeDetails(isMissingFromServer: false),
            queue: queue,
            localROMRepository: localROMRepository
        )

        viewModel.deleteFromThisAppleTV()

        #expect(localROMRepository.deletedROMIds == [Self.romId])
        #expect(queue.removedRomIds == [Self.romId])
        #expect(viewModel.isDownloaded == false)
    }

    // MARK: - Variants

    @Test func aGameWithoutSiblingsOffersNoChoice() async {
        let viewModel = makeViewModel(details: makeDetails(isMissingFromServer: false), queue: FakeDetailDownloadQueue())

        await viewModel.load()

        #expect(!viewModel.hasVariantChoice)
        #expect(viewModel.selectedRom.id == Self.romId)
    }

    @Test func playDownloadsTheSelectedVariant() async {
        let queue = FakeDetailDownloadQueue()
        let viewModel = makeDiscViewModel(queue: queue)
        await viewModel.load()
        #expect(viewModel.variants.map(\.label) == ["Disc 1", "Disc 2"])

        viewModel.selectVariant(id: 2)
        viewModel.play()

        let enqueued = await waitUntil(timeout: .seconds(2)) { queue.enqueuedRomIds == [2] }
        #expect(enqueued)
        #expect(viewModel.selectedTitle == "Crash Team Racing · Disc 2")
        #expect(viewModel.rom.id == Self.romId)
    }

    @Test func gameDataBelongsToTheSelectedVariant() async {
        let statesRepository = FakeDetailStatesRepository()
        statesRepository.states = [makeStateSchema(id: 1, fileName: "slot0.state", updatedAt: Date())]
        let viewModel = makeDiscViewModel(statesRepository: statesRepository)
        await viewModel.load()
        await viewModel.loadGameData()
        #expect(viewModel.stateEntries.count == 1)

        viewModel.selectVariant(id: 2)

        #expect(viewModel.stateEntries.isEmpty)
        await viewModel.loadGameData()
        #expect(statesRepository.requestedRomIds.last == 2)
    }

    @Test func deleteRemovesOnlyTheSelectedVariant() async {
        let playbackHandler = FakeDetailPlaybackHandler()
        playbackHandler.downloadedRomIds = [Self.romId, 2]
        let localROMRepository = FakeDetailLocalROMRepository()
        localROMRepository.roms = [makeDownloadedROM(Self.romId, name: "A"), makeDownloadedROM(2, name: "B")]
        let viewModel = makeDiscViewModel(localROMRepository: localROMRepository, playbackHandler: playbackHandler)
        await viewModel.load()

        viewModel.selectVariant(id: 2)
        viewModel.deleteFromThisAppleTV()

        #expect(localROMRepository.deletedROMIds == [2])
        #expect(!viewModel.isDownloaded)
        viewModel.selectVariant(id: Self.romId)
        #expect(viewModel.isDownloaded)
    }

    @Test func aVariantMissingOnTheServerCannotBeSelected() async {
        let viewModel = makeDiscViewModel(isSecondDiscOnServer: false)
        await viewModel.load()

        viewModel.selectVariant(id: 2)

        #expect(viewModel.variantOptions.map(\.isSelectable) == [true, false])
        #expect(viewModel.selectedRom.id == Self.romId)
    }

    @Test func aDownloadedVariantMissingOnTheServerStillPlays() async {
        let playbackHandler = FakeDetailPlaybackHandler()
        playbackHandler.downloadedRomIds = [2]
        playbackHandler.makePlaybackResult = .success(makeTVPlayback(romId: 2))
        let localROMRepository = FakeDetailLocalROMRepository()
        localROMRepository.roms = [makeDownloadedROM(2, name: "B")]
        let viewModel = makeDiscViewModel(
            isSecondDiscOnServer: false,
            localROMRepository: localROMRepository,
            playbackHandler: playbackHandler
        )
        await viewModel.load()

        viewModel.selectVariant(id: 2)
        viewModel.play()

        let started = await waitUntil(timeout: .seconds(2)) { viewModel.activePlayback != nil }
        #expect(started)
        #expect(playbackHandler.playedRomIds == [2])
    }

    @Test func downloadedVariantsCanBeSelectedOffline() async {
        let playbackHandler = FakeDetailPlaybackHandler()
        playbackHandler.downloadedRomIds = [2]
        let localROMRepository = FakeDetailLocalROMRepository()
        var disc2 = makeDownloadedROM(2, name: "Crash Team Racing")
        disc2.siblingIds = [Self.romId]
        localROMRepository.roms = [disc2]
        let viewModel = makeDiscViewModel(
            isOffline: true,
            localROMRepository: localROMRepository,
            playbackHandler: playbackHandler
        )
        await viewModel.load()
        #expect(viewModel.hasVariantChoice)

        viewModel.selectVariant(id: 2)

        #expect(viewModel.selectedRom.id == 2)
        #expect(viewModel.canPlay)
    }

    @Test func openingADiscListSelectsTheFirstDisc() async {
        let viewModel = makeDiscViewModel(openedFileName: "Crash Team Racing.m3u", otherDiscIds: [2, 3])

        await viewModel.load()

        #expect(viewModel.variants.map(\.id) == [2, 3])
        #expect(viewModel.selectedRom.id == 2)
    }

    @Test func offersDownloadsTheServerNoLongerLists() async {
        let playbackHandler = FakeDetailPlaybackHandler()
        playbackHandler.downloadedRomIds = [3, 9]
        let localROMRepository = FakeDetailLocalROMRepository()
        var orphan = makeDownloadedROM(3, name: "Crash Team Racing")
        orphan.siblingIds = [Self.romId]
        localROMRepository.roms = [orphan, makeDownloadedROM(9, name: "Other Game")]
        let viewModel = makeDiscViewModel(localROMRepository: localROMRepository, playbackHandler: playbackHandler)

        await viewModel.load()

        #expect(Set(viewModel.variants.map(\.id)) == [Self.romId, 2, 3])
    }

    // MARK: - Helpers

    /// The opened ROM plus further discs of the same game.
    private func makeDiscViewModel(
        openedFileName: String = "Crash Team Racing (Disc 1).chd",
        otherDiscIds: [Int] = [2],
        isSecondDiscOnServer: Bool = true,
        isOffline: Bool = false,
        queue: FakeDetailDownloadQueue? = nil,
        localROMRepository: PLocalROMRepository? = nil,
        playbackHandler: FakeDetailPlaybackHandler? = nil,
        statesRepository: FakeDetailStatesRepository? = nil
    ) -> TVRomDetailViewModel {
        let opened = makeDisc(id: Self.romId, fileName: openedFileName)
        let others = otherDiscIds.map {
            makeDisc(id: $0, fileName: "Crash Team Racing (Disc \($0)).chd", isOnServer: isSecondDiscOnServer)
        }
        let details = makeDetails(isMissingFromServer: false, siblingIds: otherDiscIds)
        let romsRepository = FakeDetailRomsRepository(details: details)
        romsRepository.isOffline = isOffline
        romsRepository.variants = [opened] + others
        return makeViewModel(
            rom: opened,
            details: details,
            queue: queue ?? FakeDetailDownloadQueue(),
            romsRepository: romsRepository,
            localROMRepository: localROMRepository,
            playbackHandler: playbackHandler,
            statesRepository: statesRepository
        )
    }

    private func makeDisc(id: Int, fileName: String, isOnServer: Bool = true) -> Rom {
        Rom(id: id, name: "Crash Team Racing", platformId: 14, isPlayable: isOnServer, fileName: fileName)
    }

    private static let romId = 6684

    private func makeViewModel(
        rom: Rom? = nil,
        details: RomDetails,
        queue: FakeDetailDownloadQueue,
        romsRepository: FakeDetailRomsRepository? = nil,
        localROMRepository: PLocalROMRepository? = nil,
        playbackHandler: FakeDetailPlaybackHandler? = nil,
        statesRepository: FakeDetailStatesRepository? = nil,
        savesRepository: FakeDetailSavesRepository? = nil,
        streamingOffer: TVStreamingOffer? = nil
    ) -> TVRomDetailViewModel {
        let romsRepository = romsRepository ?? FakeDetailRomsRepository(details: details)
        let localROMRepository = localROMRepository ?? FakeDetailLocalROMRepository()
        let playbackHandler = playbackHandler ?? FakeDetailPlaybackHandler()
        return TVRomDetailViewModel(
            rom: rom ?? Rom(id: Self.romId, name: "Crash Team Racing", platformId: 14),
            getRomDetailsUseCase: GetRomDetailsUseCase(romsRepository: romsRepository),
            getRomVariantsUseCase: GetRomVariantsUseCase(
                romsRepository: romsRepository,
                localROMRepository: localROMRepository
            ),
            downloadQueueManager: queue,
            playbackHandler: playbackHandler,
            gameReadyCoordinator: TVGameReadyCoordinator(downloadQueueManager: queue, playbackHandler: playbackHandler),
            toggleRomFavoriteUseCase: ToggleRomFavoriteUseCase(romsRepository: romsRepository),
            localROMRepository: localROMRepository,
            favoriteStatusStore: TVFavoriteStatusStore(),
            gameDataLoader: Self.makeGameDataLoader(
                statesRepository: statesRepository ?? FakeDetailStatesRepository(),
                savesRepository: savesRepository ?? FakeDetailSavesRepository()
            ),
            getLastSyncUseCase: FakeDetailGetLastSyncUseCase(),
            collectionMembership: TVCollectionMembership(
                romId: Self.romId,
                getCollectionsUseCase: GetCollectionsUseCase(collectionsRepository: FakeCollectionsRepository()),
                updateCollectionUseCase: UpdateCollectionUseCase(collectionsRepository: FakeCollectionsRepository())
            ),
            manualRepository: FakeManualFileRepository(),
            authRepository: FakeAuthRepository(),
            streamingOffer: streamingOffer
        )
    }

    private static func makeGameDataLoader(
        statesRepository: FakeDetailStatesRepository,
        savesRepository: FakeDetailSavesRepository
    ) -> TVGameDataLoader {
        let saveStore = FakeSaveStore()
        return TVGameDataLoader(
            listStatesUseCase: ListServerStatesUseCase(repository: statesRepository),
            listSavesUseCase: ListServerSavesUseCase(repository: savesRepository),
            stateSyncCoordinator: StateSyncCoordinator(
                saveStore: saveStore,
                listStatesUseCase: ListServerStatesUseCase(repository: statesRepository),
                uploadStateUseCase: UploadStateUseCase(repository: statesRepository),
                updateStateUseCase: UpdateStateUseCase(repository: statesRepository),
                downloadStateUseCase: DownloadStateUseCase(repository: statesRepository)
            ),
            saveStore: saveStore,
            coverURLResolver: CoverURLResolver(serverURL: "https://romm.example.com")
        )
    }

    /// Polls `condition` until it is true or `timeout` elapses, used to wait
    /// on `play()`'s background redownload task.
    private func waitUntil(timeout: Duration, condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    private func makeDetails(isMissingFromServer: Bool, siblingIds: [Int] = []) -> RomDetails {
        RomDetails(
            id: Self.romId,
            name: "Crash Team Racing",
            platformId: 14,
            platformDisplayName: "PlayStation",
            siblings: siblingIds.map {
                SiblingRom(id: $0, name: nil, fsNameNoTags: "", fsNameNoExt: "", sortComparator: "")
            },
            isMissingFromServer: isMissingFromServer
        )
    }

    private func makeStateSchema(id: Int, fileName: String, updatedAt: Date) -> StateSchema {
        StateSchema(
            id: id, romId: Self.romId, userId: 1, fileName: fileName, fileNameNoTags: fileName,
            fileNameNoExt: fileName, fileExtension: "state", filePath: "", fileSizeBytes: 0,
            fullPath: "", downloadPath: "", missingFromFs: false, createdAt: updatedAt,
            updatedAt: updatedAt, emulator: nil, screenshot: nil
        )
    }

    private func makeSaveSchema(id: Int, updatedAt: Date) -> SaveSchema {
        SaveSchema(
            id: id, romId: Self.romId, userId: 1, fileName: "sram.srm", fileNameNoTags: "sram",
            fileNameNoExt: "sram", fileExtension: "srm", filePath: "", fileSizeBytes: 0,
            fullPath: "", downloadPath: "", missingFromFs: false, createdAt: updatedAt,
            updatedAt: updatedAt, emulator: nil, screenshot: nil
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
}

// MARK: - Test doubles

@MainActor
private final class FakeDetailDownloadQueue: TVDownloadQueueHandling {
    var tasks: [DownloadTask] = []
    var statusByRomId: [Int: DownloadTask.Status] = [:]
    private(set) var enqueuedRomIds: [Int] = []

    private(set) var cancelledRomIds: [Int] = []

    func status(forRomId id: Int) -> DownloadTask.Status? { statusByRomId[id] }
    func enqueue(rom: Rom) {
        enqueuedRomIds.append(rom.id)
        if statusByRomId[rom.id] == nil { statusByRomId[rom.id] = .queued }
    }
    func cancel(id: Int) { cancelledRomIds.append(id) }
    private(set) var removedRomIds: [Int] = []
    func remove(id: Int) {
        removedRomIds.append(id)
        statusByRomId[id] = nil
    }
}

private final class FakeDetailPlaybackHandler: TVRomPlaybackHandling {
    var isDownloadedResult = false
    var canPlayResult = false
    /// ROM ids on this device, on top of the two results above.
    var downloadedRomIds: Set<Int> = []
    private(set) var playedRomIds: [Int] = []
    var stateScopeResult: StateCoreScope?
    var makePlaybackResult: Result<TVPlayback, Error> = .failure(CancellationError())
    private(set) var lastResumeSlot: Int?

    func isDownloaded(rom: Rom) -> Bool { isDownloadedResult || downloadedRomIds.contains(rom.id) }
    func canPlay(rom: Rom) -> Bool { canPlayResult || downloadedRomIds.contains(rom.id) }
    func hasCore(rom: Rom) -> Bool { true }
    func makePlayback(rom: Rom, resumeSlot: Int?) async throws -> TVPlayback {
        lastResumeSlot = resumeSlot
        playedRomIds.append(rom.id)
        return try makePlaybackResult.get()
    }
    func stateScope(for rom: Rom) -> StateCoreScope? { stateScopeResult }
    func playableExtensions(for rom: Rom) -> Set<String>? { ["chd", "m3u"] }
}

private final class FakeDetailStatesRepository: PStatesRepository, @unchecked Sendable {
    var states: [StateSchema] = []
    private(set) var requestedRomIds: [Int] = []
    func listServerStates(romId: Int) async throws -> [StateSchema] {
        requestedRomIds.append(romId)
        return states
    }
    func uploadState(romId: Int, emulator: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> StateSchema {
        fatalError("not used in these tests")
    }
    func updateState(id: Int, emulator: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> StateSchema {
        fatalError("not used in these tests")
    }
    func downloadState(id: Int) async throws -> Data { fatalError("not used in these tests") }
    func deleteStates(ids: [Int]) async throws {}
}

private final class FakeDetailSavesRepository: PSavesRepository, @unchecked Sendable {
    var saves: [SaveSchema] = []
    func listServerSaves(romId: Int) async throws -> [SaveSchema] { saves }
    func uploadSave(romId: Int, emulator: String?, slot: String?, deviceId: String?, sessionId: String?, autocleanup: Bool?, overwrite: Bool?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> SaveSchema {
        fatalError("not used in these tests")
    }
    func updateSave(id: Int, emulator: String?, deviceId: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> SaveSchema {
        fatalError("not used in these tests")
    }
    func downloadSave(id: Int, deviceId: String?, sessionId: String?) async throws -> Data { fatalError("not used in these tests") }
    func deleteSaves(ids: [Int]) async throws {}
    func confirmDownload(id: Int, deviceId: String) async throws -> SaveSchema { fatalError("not used in these tests") }
}

private final class FakeDetailGetLastSyncUseCase: PGetLastSyncUseCase {
    func execute(romId: Int) -> SyncMetadata? { nil }
}

private final class FakeDetailRomsRepository: PRomsRepository, @unchecked Sendable {
    let details: RomDetails
    var isOffline = false
    var variants: [Rom] = []
    private(set) var toggledRomIds: [Int] = []

    init(details: RomDetails) {
        self.details = details
    }

    func getRomDetails(id: Int) async throws -> RomDetails {
        if isOffline { throw URLError(.notConnectedToInternet) }
        return details
    }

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
    func getRoms(byIds romIds: [Int]) async throws -> [Rom] { variants.filter { romIds.contains($0.id) } }
    func toggleRomFavorite(romId: Int, isFavorite: Bool) async throws { toggledRomIds.append(romId) }
    func isRomFavorite(romId: Int) async throws -> Bool { false }
    func updateLastPlayed(romId: Int) async throws { fatalError("not used in these tests") }
    func searchRoms(query: String) async throws -> [Rom] { fatalError("not used in these tests") }
    func searchRomsLegacy(query: String) async throws -> [Rom] { fatalError("not used in these tests") }
    func getRecommendations(limit: Int) async throws -> [Recommendation] { fatalError("not used in these tests") }
}

private final class FakeDetailLocalROMRepository: PLocalROMRepository, @unchecked Sendable {
    let romsBaseURL = FileManager.default.temporaryDirectory
    var roms: [DownloadedROM] = []
    private(set) var deletedROMIds: [Int] = []

    func getAllDownloadedROMs() throws -> [DownloadedROM] { roms }
    func getDownloadedROMsByPlatform() throws -> [String: [DownloadedROM]] { Dictionary(grouping: roms, by: \.platformName) }
    func getDownloadedROM(byId id: Int) throws -> DownloadedROM? { roms.first { $0.id == id } }
    func saveDownloadedROM(_ rom: DownloadedROM) throws { roms.append(rom) }
    func deleteDownloadedROM(_ rom: DownloadedROM) throws {
        deletedROMIds.append(rom.id)
        roms.removeAll { $0.id == rom.id }
    }
    func getTotalDownloadedSize() throws -> Int64 { roms.reduce(0) { $0 + $1.totalSizeBytes } }
    func getDownloadedROMsCount() throws -> Int { roms.count }
}
