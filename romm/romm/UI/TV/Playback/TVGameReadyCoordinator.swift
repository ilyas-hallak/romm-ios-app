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

    /// The message of the most recent redownload attempt that ended in
    /// `.failed`, kept per ROM until the screen showing it dismisses it.
    /// Outliving `redownloadingRomIds` is the point: that set empties the
    /// moment the attempt ends, but the overlay showing the failure needs to
    /// stay up until the user acknowledges it.
    private(set) var redownloadFailures: [Int: String] = [:]

    private let downloadQueueManager: TVDownloadQueueHandling
    private let playbackHandler: TVRomPlaybackHandling

    /// Poll cadence while waiting for a redownload to land.
    private let pollInterval: Duration
    /// Gives up once nothing in the queue has moved for this long. Not a limit
    /// on the whole download, a large game simply takes its time.
    private let stallTimeout: Duration

    init(
        downloadQueueManager: TVDownloadQueueHandling,
        playbackHandler: TVRomPlaybackHandling,
        stallTimeout: Duration = .seconds(180),
        pollInterval: Duration = .milliseconds(500)
    ) {
        self.downloadQueueManager = downloadQueueManager
        self.playbackHandler = playbackHandler
        self.stallTimeout = stallTimeout
        self.pollInterval = pollInterval
    }

    func isRedownloading(romId: Int) -> Bool {
        redownloadingRomIds.contains(romId)
    }

    /// Live status of a redownload in progress, for a screen to show a
    /// percentage rather than just a spinner.
    func downloadStatus(forRomId romId: Int) -> DownloadTask.Status? {
        downloadQueueManager.status(forRomId: romId)
    }

    func redownloadFailure(forRomId romId: Int) -> String? {
        redownloadFailures[romId]
    }

    /// Acknowledges a shown failure, so the overlay for that ROM goes away.
    func dismissRedownloadFailure(romId: Int) {
        redownloadFailures.removeValue(forKey: romId)
    }

    /// Stops a redownload a screen is waiting on. The waiting `makeReady`
    /// call picks the cancellation up on its next poll and ends as `.failed`.
    func cancelRedownload(romId: Int) {
        guard isRedownloading(romId: romId) else { return }
        downloadQueueManager.cancel(id: romId)
    }

    /// Makes `rom` playable, enqueuing a redownload first if its files are
    /// gone, and returns once it can be played or the attempt ends.
    func makeReady(rom: Rom) async -> GameReadyOutcome {
        if playbackHandler.canPlay(rom: rom) { return .ready }

        redownloadFailures.removeValue(forKey: rom.id)

        guard playbackHandler.hasCore(rom: rom) else {
            // No core ships for this platform, queuing a download would
            // never fix that.
            let message = TVPlaybackError.noCore.errorDescription ?? "This platform can't be played on Apple TV yet."
            redownloadFailures[rom.id] = message
            return .failed(message)
        }

        redownloadingRomIds.insert(rom.id)
        // The queue takes a finished row as "already on the device", but the
        // files are gone: deleted, or cleared by tvOS.
        if downloadQueueManager.status(forRomId: rom.id) == .finished {
            downloadQueueManager.remove(id: rom.id)
        }
        downloadQueueManager.enqueue(rom: rom)
        let outcome = await waitForRedownload(of: rom)
        redownloadingRomIds.remove(rom.id)
        if case .failed(let message) = outcome {
            redownloadFailures[rom.id] = message
        }
        return outcome
    }

    private func waitForRedownload(of rom: Rom) async -> GameReadyOutcome {
        var progress = queueProgress(romId: rom.id)
        // Counted in polls, not in wall time: a busy main actor delays the
        // polls and must not look like a stalled download.
        var stalledFor = Duration.zero

        while stalledFor < stallTimeout {
            if Task.isCancelled { return .cancelled }

            if playbackHandler.canPlay(rom: rom) { return .ready }

            stalledFor += pollInterval

            switch downloadQueueManager.status(forRomId: rom.id) {
            case .failed(let message):
                return .failed(message)
            case .cancelled, nil:
                // A download cancelled before its first transfer leaves no row.
                return .failed("Downloading \(rom.name) was cancelled.")
            case .finished:
                return .failed("\(rom.name) was downloaded, but has no file this Apple TV can play.")
            case .finalizing:
                // Reports no progress, however long filing a large game takes.
                stalledFor = .zero
            case .queued, .downloading:
                break
            }

            let newProgress = queueProgress(romId: rom.id)
            if newProgress != progress {
                progress = newProgress
                stalledFor = .zero
            }

            try? await Task.sleep(for: pollInterval)
        }

        return .failed("Downloading \(rom.name) is taking longer than expected. Try again.")
    }

    /// The other downloads count too, this one may be waiting behind them.
    private func queueProgress(romId: Int) -> [DownloadTask.Status?] {
        [downloadQueueManager.status(forRomId: romId)] + downloadQueueManager.tasks.map(\.status)
    }
}
