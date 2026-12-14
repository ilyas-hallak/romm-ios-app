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

    // MARK: - Helpers

    private static let romId = 6684

    private func makeViewModel(details: RomDetails, queue: FakeDetailDownloadQueue) -> TVRomDetailViewModel {
        let playbackHandler = FakeDetailPlaybackHandler()
        return TVRomDetailViewModel(
            rom: Rom(id: Self.romId, name: "Crash Team Racing", platformId: 14),
            getRomDetailsUseCase: GetRomDetailsUseCase(romsRepository: FakeDetailRomsRepository(details: details)),
            downloadQueueManager: queue,
            playbackHandler: playbackHandler,
            gameReadyCoordinator: TVGameReadyCoordinator(downloadQueueManager: queue, playbackHandler: playbackHandler),
            getLastSyncUseCase: FakeDetailGetLastSyncUseCase()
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

    private func makeDetails(isMissingFromServer: Bool) -> RomDetails {
        RomDetails(
            id: Self.romId,
            name: "Crash Team Racing",
            platformId: 14,
            platformDisplayName: "PlayStation",
            isMissingFromServer: isMissingFromServer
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
    func enqueue(rom: Rom) { enqueuedRomIds.append(rom.id) }
    func cancel(id: Int) { cancelledRomIds.append(id) }
}

private final class FakeDetailPlaybackHandler: TVRomPlaybackHandling {
    func isDownloaded(rom: Rom) -> Bool { false }
    func canPlay(rom: Rom) -> Bool { false }
    func hasCore(rom: Rom) -> Bool { true }
    func makePlayback(rom: Rom, resumeSlot: Int?) async throws -> TVPlayback { throw CancellationError() }
}

private final class FakeDetailGetLastSyncUseCase: PGetLastSyncUseCase {
    func execute(romId: Int) -> SyncMetadata? { nil }
}

private final class FakeDetailRomsRepository: PRomsRepository, @unchecked Sendable {
    let details: RomDetails

    init(details: RomDetails) {
        self.details = details
    }

    func getRomDetails(id: Int) async throws -> RomDetails { details }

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
    func getRoms(byIds romIds: [Int]) async throws -> [Rom] { fatalError("not used in these tests") }
    func toggleRomFavorite(romId: Int, isFavorite: Bool) async throws { fatalError("not used in these tests") }
    func isRomFavorite(romId: Int) async throws -> Bool { fatalError("not used in these tests") }
    func updateLastPlayed(romId: Int) async throws { fatalError("not used in these tests") }
    func searchRoms(query: String) async throws -> [Rom] { fatalError("not used in these tests") }
    func searchRomsLegacy(query: String) async throws -> [Rom] { fatalError("not used in these tests") }
    func getRecommendations(limit: Int) async throws -> [Recommendation] { fatalError("not used in these tests") }
}
