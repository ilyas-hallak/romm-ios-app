//
//  TVGameReadyCoordinator.swift
//  romm
//
//  Makes a ROM playable before it is handed to the player: tvOS can purge a
//  downloaded game's files from the cache at any time, so "play" everywhere
//  on this platform (Detail, Continue Playing, the Top Shelf deep link, the
//  Downloads tab) means "play, redownloading first if needed". This is that
//  logic exactly once, instead of duplicated per screen.
//

import Foundation
import Observation

/// How an attempt to make a ROM ready to play ended.
enum GameReadyOutcome: Equatable {
    case ready
    case failed(String)
    /// The caller's own task was cancelled while waiting, e.g. the screen
    /// that asked went away. The redownload itself keeps running.
    case cancelled
}

@Observable
@MainActor
final class TVGameReadyCoordinator {
    /// ROMs this coordinator is currently waiting on a redownload for, so a
    /// screen can show its own "downloading again" state without tracking it
    /// itself. A set, not a single id, because more than one screen can wait
    /// on different ROMs at the same time.
    private(set) var redownloadingRomIds: Set<Int> = []

    private let downloadQueueManager: TVDownloadQueueHandling
    private let playbackHandler: TVRomPlaybackHandling

    /// Poll cadence while waiting for a redownload to land.
    private static let pollInterval: Duration = .milliseconds(500)
    /// Gives up waiting after this long, rather than polling forever if the
    /// queue never reaches a final state.
    private static let timeout: Duration = .seconds(180)

    init(downloadQueueManager: TVDownloadQueueHandling, playbackHandler: TVRomPlaybackHandling) {
        self.downloadQueueManager = downloadQueueManager
        self.playbackHandler = playbackHandler
    }

    func isRedownloading(romId: Int) -> Bool {
        redownloadingRomIds.contains(romId)
    }

    /// Makes `rom` playable, enqueuing a redownload first if its files are
    /// gone, and returns once it can be played or the attempt ends.
    func makeReady(rom: Rom) async -> GameReadyOutcome {
        if playbackHandler.canPlay(rom: rom) { return .ready }

        guard playbackHandler.hasCore(rom: rom) else {
            // No core ships for this platform, queuing a download would
            // never fix that.
            return .failed(TVPlaybackError.noCore.errorDescription ?? "This platform can't be played on Apple TV yet.")
        }

        redownloadingRomIds.insert(rom.id)
        downloadQueueManager.enqueue(rom: rom)
        let outcome = await waitForRedownload(of: rom)
        redownloadingRomIds.remove(rom.id)
        return outcome
    }

    private func waitForRedownload(of rom: Rom) async -> GameReadyOutcome {
        let deadline = ContinuousClock.now + Self.timeout

        while ContinuousClock.now < deadline {
            if Task.isCancelled { return .cancelled }

            if playbackHandler.canPlay(rom: rom) { return .ready }

            switch downloadQueueManager.status(forRomId: rom.id) {
            case .failed(let message):
                return .failed(message)
            case .cancelled:
                return .failed("Downloading \(rom.name) was cancelled.")
            default:
                break
            }

            try? await Task.sleep(for: Self.pollInterval)
        }

        return .failed("Downloading \(rom.name) is taking longer than expected. Try again.")
    }
}
