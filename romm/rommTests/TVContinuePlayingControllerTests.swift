import Foundation
import Testing
@testable import romm

@MainActor
struct TVContinuePlayingControllerTests {
    private let getContinuePlaying = FakeGetContinuePlaying()
    private let playbackHandler = FakeTVRomPlaybackHandling()
    private let publisher = RecordingContinuePlayingPublisher()
    private let queueHandling = FakeTVDownloadQueueHandling()

    private func makeController() -> TVContinuePlayingController {
        TVContinuePlayingController(
            getContinuePlaying: getContinuePlaying,
            playbackHandler: playbackHandler,
            publisher: publisher,
            gameReadyCoordinator: TVGameReadyCoordinator(
                downloadQueueManager: queueHandling,
                playbackHandler: playbackHandler
            ),
            getLastSyncUseCase: NoLastSync()
        )
    }

    private func entry(_ id: Int, resumeSlot: Int? = nil) -> ContinuePlayingEntry {
        ContinuePlayingEntry(
            rom: makeDownloadedROM(id, name: "Game \(id)", lastPlayedAt: Date()),
            lastPlayedAt: Date(),
            resumeSlot: resumeSlot
        )
    }

    @Test func reloadKeepsTheOrderAndPublishesTheSameList() {
        getContinuePlaying.entries = [entry(3), entry(1), entry(2)]
        let controller = makeController()

        controller.reload()

        #expect(controller.entries.map(\.id) == [3, 1, 2])
        #expect(publisher.published.last?.map(\.id) == [3, 1, 2])
    }

    @Test func reloadKeepsGamesWhoseFilesWereRemoved() {
        getContinuePlaying.entries = [entry(1), entry(2)]
        playbackHandler.unplayableRomIds = [1]
        let controller = makeController()

        controller.reload()

        #expect(controller.entries.map(\.id) == [1, 2])
    }

    @Test func playingAGameWhoseFilesWereRemovedRedownloadsThenStarts() async {
        playbackHandler.canPlayResult = false
        playbackHandler.makePlaybackResult = .success(makePlayback(romId: 1, resumeSlot: nil))
        queueHandling.onEnqueue = { [weak playbackHandler] _ in
            playbackHandler?.canPlayResult = true
        }
        let controller = makeController()

        await controller.play(entry(1))

        #expect(queueHandling.enqueuedRomIds == [1])
        #expect(controller.activePlayback?.romId == 1)
        #expect(controller.isRedownloading(romId: 1) == false)
    }

    @Test func playingAGameWhoseRedownloadFailsShowsAnErrorAndStaysPut() async {
        playbackHandler.canPlayResult = false
        queueHandling.onEnqueue = { [queueHandling] rom in
            queueHandling.statusByRomId[rom.id] = .failed("No connection")
        }
        let controller = makeController()

        await controller.play(entry(1))

        #expect(controller.activePlayback == nil)
        #expect(controller.errorMessage == "No connection")
    }

    @Test func reloadCapsTheList() {
        getContinuePlaying.entries = (1...15).map { entry($0) }
        let controller = makeController()

        controller.reload()

        #expect(controller.entries.count == TVContinuePlayingController.limit)
    }

    @Test func playingAnEntryResumesFromItsSlot() async {
        playbackHandler.makePlaybackResult = .success(makePlayback(romId: 1, resumeSlot: 4))
        let controller = makeController()

        await controller.play(entry(1, resumeSlot: 4))

        #expect(playbackHandler.lastResumeSlot == 4)
        #expect(controller.activePlayback?.romId == 1)
    }

    @Test func aDeepLinkStartsTheMatchingGame() async {
        getContinuePlaying.entries = [entry(1), entry(2, resumeSlot: 1)]
        playbackHandler.makePlaybackResult = .success(makePlayback(romId: 2, resumeSlot: 1))
        let controller = makeController()

        await controller.play(romId: 2)

        #expect(playbackHandler.lastResumeSlot == 1)
        #expect(controller.activePlayback?.romId == 2)
        #expect(controller.errorMessage == nil)
    }

    @Test func aDeepLinkToAGameThatIsGoneShowsAnError() async {
        getContinuePlaying.entries = [entry(1)]
        let controller = makeController()

        await controller.play(romId: 9)

        #expect(controller.activePlayback == nil)
        #expect(controller.errorMessage != nil)
    }

    @Test func aDeepLinkDoesNotReplaceARunningGame() async {
        getContinuePlaying.entries = [entry(1), entry(2)]
        playbackHandler.makePlaybackResult = .success(makePlayback(romId: 1, resumeSlot: nil))
        let controller = makeController()
        await controller.play(romId: 1)

        await controller.play(romId: 2)

        #expect(controller.activePlayback?.romId == 1)
        #expect(playbackHandler.makePlaybackCallCount == 1)
    }

    @Test func aSecondClickWhileAGameStartsIsIgnored() async {
        playbackHandler.makePlaybackResult = .success(makePlayback(romId: 1, resumeSlot: nil))
        let controller = makeController()

        await controller.play(entry(1))
        await controller.play(entry(2))

        #expect(controller.activePlayback?.romId == 1)
        #expect(playbackHandler.makePlaybackCallCount == 1)
    }

    @Test func endingPlaybackRefreshesTheList() async {
        playbackHandler.makePlaybackResult = .success(makePlayback(romId: 1, resumeSlot: nil))
        let controller = makeController()
        await controller.play(entry(1))
        getContinuePlaying.entries = [entry(1)]

        controller.endPlayback()

        #expect(controller.activePlayback == nil)
        #expect(controller.entries.map(\.id) == [1])
    }

    @Test func clearingEmptiesTheTopShelf() {
        getContinuePlaying.entries = [entry(1)]
        let controller = makeController()
        controller.reload()

        controller.clear()

        #expect(controller.entries.isEmpty)
        #expect(publisher.published.last?.isEmpty == true)
    }

    private func makePlayback(romId: Int, resumeSlot: Int?) -> TVPlayback {
        TVPlayback(
            romFileURL: FileManager.default.temporaryDirectory.appendingPathComponent("rom-\(romId)"),
            romId: romId,
            core: .snes9x,
            resumeSlot: resumeSlot,
            cloudSync: nil,
            sharesStatesWithIPhone: false,
            controllerProfilePreference: nil
        )
    }
}

private final class FakeGetContinuePlaying: PGetContinuePlayingUseCase {
    var entries: [ContinuePlayingEntry] = []
    func execute() throws -> [ContinuePlayingEntry] { entries }
}

@MainActor
private final class RecordingContinuePlayingPublisher: TVContinuePlayingPublishing {
    private(set) var published: [[ContinuePlayingEntry]] = []
    func publish(_ entries: [ContinuePlayingEntry]) { published.append(entries) }
}

private struct NoLastSync: PGetLastSyncUseCase {
    func execute(romId: Int) -> SyncMetadata? { nil }
}
