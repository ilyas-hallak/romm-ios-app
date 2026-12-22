//
//  TVContinuePlayingController.swift
//  romm
//
//  The games last played on this Apple TV, shared by the Home row, the Top
//  Shelf and its deep link, so all three show and start the same thing.
//

import Foundation
import Observation

/// Gets the Continue Playing list every time it is rebuilt, so the Top Shelf
/// can show the same games.
@MainActor
protocol TVContinuePlayingPublishing {
    func publish(_ entries: [ContinuePlayingEntry])
}

@Observable
@MainActor
final class TVContinuePlayingController {
    /// The Top Shelf shows one row, more than this rarely fits on screen.
    static let limit = 10

    private(set) var entries: [ContinuePlayingEntry] = []
    var activePlayback: TVPlayback?
    var errorMessage: String?
    /// Set while the BIOS sync runs, so a second click can't start a second game.
    private var isStarting = false
    /// The entry `play(_:)` is currently making ready, so the screen can show
    /// the shared redownload overlay for it.
    private(set) var activeEntry: ContinuePlayingEntry?

    let getLastSyncUseCase: PGetLastSyncUseCase

    private let getContinuePlaying: PGetContinuePlayingUseCase
    private let playbackHandler: TVRomPlaybackHandling
    private let publisher: TVContinuePlayingPublishing
    private let gameReadyCoordinator: TVGameReadyCoordinator

    init(
        getContinuePlaying: PGetContinuePlayingUseCase,
        playbackHandler: TVRomPlaybackHandling,
        publisher: TVContinuePlayingPublishing,
        gameReadyCoordinator: TVGameReadyCoordinator,
        getLastSyncUseCase: PGetLastSyncUseCase
    ) {
        self.getContinuePlaying = getContinuePlaying
        self.playbackHandler = playbackHandler
        self.publisher = publisher
        self.gameReadyCoordinator = gameReadyCoordinator
        self.getLastSyncUseCase = getLastSyncUseCase
    }

    func title(for entry: ContinuePlayingEntry) -> String {
        entry.rom.title(among: entries.map(\.rom))
    }

    func isRedownloading(romId: Int) -> Bool {
        gameReadyCoordinator.isRedownloading(romId: romId)
    }

    var redownloadStatus: DownloadTask.Status? {
        guard let id = activeEntry?.id else { return nil }
        return gameReadyCoordinator.downloadStatus(forRomId: id)
    }

    var redownloadFailureMessage: String? {
        guard let id = activeEntry?.id else { return nil }
        return gameReadyCoordinator.redownloadFailure(forRomId: id)
    }

    func cancelRedownload() {
        guard let id = activeEntry?.id else { return }
        gameReadyCoordinator.cancelRedownload(romId: id)
    }

    func dismissRedownloadFailure() {
        guard let id = activeEntry?.id else { return }
        gameReadyCoordinator.dismissRedownloadFailure(romId: id)
        activeEntry = nil
    }

    func reload() {
        let played = (try? getContinuePlaying.execute()) ?? []
        // A game tvOS purged from the cache stays here too, its cover and
        // title are still known, and a click redownloads it before starting.
        entries = Array(played.prefix(Self.limit))
        publisher.publish(entries)
    }

    /// A game that is already running keeps running, the player owns a
    /// single shared core.
    func play(_ entry: ContinuePlayingEntry) async {
        guard activePlayback == nil, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        errorMessage = nil
        activeEntry = entry
        let rom = entry.rom.toRom()

        switch await gameReadyCoordinator.makeReady(rom: rom) {
        case .ready:
            activeEntry = nil
            do {
                activePlayback = try await playbackHandler.makePlayback(rom: rom, resumeSlot: entry.resumeSlot)
            } catch {
                errorMessage = error.localizedDescription
            }
        case .failed:
            // Shown and dismissed through the overlay, via
            // `redownloadFailureMessage` and `dismissRedownloadFailure()`.
            break
        case .cancelled:
            activeEntry = nil
        }
    }

    /// A Top Shelf item was picked.
    func play(romId: Int) async {
        guard activePlayback == nil, !isStarting else { return }
        reload()
        guard let entry = entries.first(where: { $0.id == romId }) else {
            errorMessage = "This game is no longer on this Apple TV."
            return
        }
        await play(entry)
    }

    func endPlayback() {
        activePlayback = nil
        reload()
    }

    func clear() {
        entries = []
        publisher.publish([])
    }
}
