//
//  TVGameReadyCoordinatorTests.swift
//  rommTests
//
//  Making a ROM playable: the shared redownload-and-wait flow every tvOS
//  entry point that can start a game goes through.
//

import Testing
import Foundation
@testable import romm

@MainActor
struct TVGameReadyCoordinatorTests {

    @Test func alreadyPlayableReturnsReadyWithoutEnqueuing() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = true
        let queueHandling = FakeTVDownloadQueueHandling()
        let coordinator = makeCoordinator(queueHandling: queueHandling, playbackHandler: playbackHandler)

        let outcome = await coordinator.makeReady(rom: makeRom(id: 1))

        #expect(outcome == .ready)
        #expect(queueHandling.enqueuedRomIds.isEmpty)
        #expect(coordinator.isRedownloading(romId: 1) == false)
    }

    @Test func missingFileRedownloadsAndBecomesReady() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        let queueHandling = FakeTVDownloadQueueHandling()
        // Simulates the download finishing a little after the coordinator
        // starts waiting, so there is a real window where it is still
        // waiting, instead of the file already being there on the first poll.
        queueHandling.onEnqueue = { [weak playbackHandler] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(50))
                playbackHandler?.canPlayResult = true
            }
        }
        let coordinator = makeCoordinator(queueHandling: queueHandling, playbackHandler: playbackHandler)

        async let outcome = coordinator.makeReady(rom: makeRom(id: 1))

        let wasRedownloading = await waitUntil(timeout: .seconds(2)) { coordinator.isRedownloading(romId: 1) }
        #expect(wasRedownloading)

        #expect(await outcome == .ready)
        #expect(queueHandling.enqueuedRomIds == [1])
        #expect(coordinator.isRedownloading(romId: 1) == false)
    }

    @Test func noCoreFailsWithoutEnqueuing() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        playbackHandler.hasCoreResult = false
        let queueHandling = FakeTVDownloadQueueHandling()
        let coordinator = makeCoordinator(queueHandling: queueHandling, playbackHandler: playbackHandler)

        let outcome = await coordinator.makeReady(rom: makeRom(id: 1))

        guard case .failed = outcome else {
            Issue.record("Expected .failed, got \(outcome)")
            return
        }
        #expect(queueHandling.enqueuedRomIds.isEmpty)
    }

    @Test func downloadFailureIsSurfacedWithTheQueuesMessage() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        let queueHandling = FakeTVDownloadQueueHandling()
        queueHandling.onEnqueue = { rom in
            queueHandling.statusByRomId[rom.id] = .failed("Server unreachable")
        }
        let coordinator = makeCoordinator(queueHandling: queueHandling, playbackHandler: playbackHandler)

        let outcome = await coordinator.makeReady(rom: makeRom(id: 1))

        #expect(outcome == .failed("Server unreachable"))
        #expect(coordinator.isRedownloading(romId: 1) == false)
    }

    @Test func userCancelledDownloadIsSurfacedAsFailed() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        let queueHandling = FakeTVDownloadQueueHandling()
        queueHandling.onEnqueue = { rom in
            queueHandling.statusByRomId[rom.id] = .cancelled
        }
        let coordinator = makeCoordinator(queueHandling: queueHandling, playbackHandler: playbackHandler)

        let outcome = await coordinator.makeReady(rom: makeRom(id: 1, name: "Chrono Trigger"))

        #expect(outcome == .failed("Downloading Chrono Trigger was cancelled."))
    }

    @Test func exposesTheQueuesLiveProgressWhileWaiting() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        let queueHandling = FakeTVDownloadQueueHandling()
        queueHandling.onEnqueue = { rom in
            queueHandling.statusByRomId[rom.id] = .downloading(progress: 0.42)
        }
        let coordinator = makeCoordinator(queueHandling: queueHandling, playbackHandler: playbackHandler)

        async let outcome = coordinator.makeReady(rom: makeRom(id: 1))

        let sawProgress = await waitUntil(timeout: .seconds(2)) {
            coordinator.downloadStatus(forRomId: 1) == .downloading(progress: 0.42)
        }
        #expect(sawProgress)

        queueHandling.statusByRomId[1] = .failed("stop waiting")
        _ = await outcome
    }

    @Test func cancellingARedownloadStopsTheQueueEntry() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        let queueHandling = FakeTVDownloadQueueHandling()
        let coordinator = makeCoordinator(queueHandling: queueHandling, playbackHandler: playbackHandler)

        async let outcome = coordinator.makeReady(rom: makeRom(id: 1))
        _ = await waitUntil(timeout: .seconds(2)) { coordinator.isRedownloading(romId: 1) }

        coordinator.cancelRedownload(romId: 1)

        #expect(queueHandling.cancelledRomIds == [1])
        queueHandling.statusByRomId[1] = .cancelled
        _ = await outcome
    }

    @Test func cancelRedownloadIsANoOpWhenNothingIsWaiting() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        let queueHandling = FakeTVDownloadQueueHandling()
        let coordinator = makeCoordinator(queueHandling: queueHandling, playbackHandler: playbackHandler)

        coordinator.cancelRedownload(romId: 1)

        #expect(queueHandling.cancelledRomIds.isEmpty)
    }

    @Test func aFailureStaysUntilDismissedEvenAfterWaitingEnds() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        let queueHandling = FakeTVDownloadQueueHandling()
        queueHandling.onEnqueue = { rom in
            queueHandling.statusByRomId[rom.id] = .failed("Server unreachable")
        }
        let coordinator = makeCoordinator(queueHandling: queueHandling, playbackHandler: playbackHandler)

        _ = await coordinator.makeReady(rom: makeRom(id: 1))

        #expect(coordinator.isRedownloading(romId: 1) == false)
        #expect(coordinator.redownloadFailure(forRomId: 1) == "Server unreachable")

        coordinator.dismissRedownloadFailure(romId: 1)

        #expect(coordinator.redownloadFailure(forRomId: 1) == nil)
    }

    @Test func aFreshAttemptClearsThePreviousFailure() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        let queueHandling = FakeTVDownloadQueueHandling()
        queueHandling.onEnqueue = { rom in
            queueHandling.statusByRomId[rom.id] = .failed("Server unreachable")
        }
        let coordinator = makeCoordinator(queueHandling: queueHandling, playbackHandler: playbackHandler)
        _ = await coordinator.makeReady(rom: makeRom(id: 1))
        #expect(coordinator.redownloadFailure(forRomId: 1) != nil)

        // A real queue would clear the old failed row the moment it accepts a
        // fresh attempt, so the fake does the same here.
        queueHandling.statusByRomId[1] = nil
        queueHandling.onEnqueue = { [weak playbackHandler] _ in
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(20))
                playbackHandler?.canPlayResult = true
            }
        }
        let outcome = await coordinator.makeReady(rom: makeRom(id: 1))

        #expect(outcome == .ready)
        #expect(coordinator.redownloadFailure(forRomId: 1) == nil)
    }

    @Test func callerCancellingItsOwnWaitReportsCancelledWithoutStoppingTheDownload() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        let queueHandling = FakeTVDownloadQueueHandling()
        let coordinator = makeCoordinator(queueHandling: queueHandling, playbackHandler: playbackHandler)

        let task = Task { await coordinator.makeReady(rom: makeRom(id: 1)) }
        _ = await waitUntil(timeout: .seconds(2)) { queueHandling.enqueuedRomIds.contains(1) }
        task.cancel()

        let outcome = await task.value
        #expect(outcome == .cancelled)
        // The queue was never told to stop, only this caller stopped waiting.
        #expect(queueHandling.enqueuedRomIds == [1])
    }

    /// The time limit is about a stalled queue, not about large games.
    @Test func aDownloadThatKeepsMovingOutlastsTheTimeout() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        let queueHandling = FakeTVDownloadQueueHandling()
        queueHandling.onEnqueue = { queueHandling.statusByRomId[$0.id] = .downloading(progress: 0) }
        var polls = 0
        playbackHandler.onCanPlay = {
            polls += 1
            // Moves on every third poll only, still well within the limit.
            queueHandling.statusByRomId[1] = .downloading(progress: Double(polls / 3) / 10)
            playbackHandler.canPlayResult = polls == 30
        }
        let coordinator = makeCoordinator(
            queueHandling: queueHandling, playbackHandler: playbackHandler, pollsBeforeGivingUp: 5
        )

        #expect(await coordinator.makeReady(rom: makeRom(id: 1)) == .ready)
    }

    @Test func cancellingBeforeTheFirstTransferEndsTheWait() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        let queueHandling = FakeTVDownloadQueueHandling()
        queueHandling.onCancel = { queueHandling.statusByRomId[$0] = nil }
        let coordinator = makeCoordinator(queueHandling: queueHandling, playbackHandler: playbackHandler)

        async let outcome = coordinator.makeReady(rom: makeRom(id: 1, name: "Chrono Trigger"))
        _ = await waitUntil(timeout: .seconds(2)) { coordinator.isRedownloading(romId: 1) }
        coordinator.cancelRedownload(romId: 1)

        #expect(await outcome == .failed("Downloading Chrono Trigger was cancelled."))
    }

    /// Filing a large game reports no progress of its own.
    @Test func filingAGameOutlastsTheTimeout() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        let queueHandling = FakeTVDownloadQueueHandling()
        queueHandling.onEnqueue = { rom in
            queueHandling.statusByRomId[rom.id] = .finalizing
        }
        var polls = 0
        playbackHandler.onCanPlay = {
            polls += 1
            playbackHandler.canPlayResult = polls == 20
        }
        let coordinator = makeCoordinator(
            queueHandling: queueHandling, playbackHandler: playbackHandler, pollsBeforeGivingUp: 5
        )

        #expect(await coordinator.makeReady(rom: makeRom(id: 1)) == .ready)
    }

    @Test func aDownloadThatStopsMovingIsGivenUp() async {
        let playbackHandler = FakeTVRomPlaybackHandling()
        playbackHandler.canPlayResult = false
        let queueHandling = FakeTVDownloadQueueHandling()
        queueHandling.onEnqueue = { rom in
            queueHandling.statusByRomId[rom.id] = .downloading(progress: 0.4)
        }
        let coordinator = makeCoordinator(
            queueHandling: queueHandling, playbackHandler: playbackHandler, pollsBeforeGivingUp: 5
        )

        guard case .failed = await coordinator.makeReady(rom: makeRom(id: 1)) else {
            Issue.record("Expected the wait to end")
            return
        }
    }

    // MARK: - Helpers

    private func makeCoordinator(
        queueHandling: TVDownloadQueueHandling,
        playbackHandler: TVRomPlaybackHandling
    ) -> TVGameReadyCoordinator {
        TVGameReadyCoordinator(downloadQueueManager: queueHandling, playbackHandler: playbackHandler)
    }

    private func makeCoordinator(
        queueHandling: TVDownloadQueueHandling,
        playbackHandler: TVRomPlaybackHandling,
        pollsBeforeGivingUp: Int
    ) -> TVGameReadyCoordinator {
        let pollInterval = Duration.milliseconds(5)
        return TVGameReadyCoordinator(
            downloadQueueManager: queueHandling,
            playbackHandler: playbackHandler,
            stallTimeout: pollInterval * pollsBeforeGivingUp,
            pollInterval: pollInterval
        )
    }

    private func makeRom(id: Int, name: String = "Chrono Trigger") -> Rom {
        Rom(id: id, name: name, platformId: 0, platformSlug: "snes")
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
