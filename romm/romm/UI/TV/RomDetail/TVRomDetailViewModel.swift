//
//  TVRomDetailViewModel.swift
//  romm
//
//  Cover, metadata and the Play action for one ROM.
//

import Foundation
import Observation

@Observable
@MainActor
final class TVRomDetailViewModel {
    let rom: Rom

    private(set) var details: RomDetails?
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    /// The running game, presented full screen while set.
    var activePlayback: TVPlayback?

    private let getRomDetailsUseCase: GetRomDetailsUseCase
    private let downloadQueueManager: TVDownloadQueueHandling
    private let playbackHandler: TVRomPlaybackHandling
    private let gameReadyCoordinator: TVGameReadyCoordinator
    private let toggleRomFavoriteUseCase: ToggleRomFavoriteUseCase
    private let localROMRepository: PLocalROMRepository
    private let favoriteStatusStore: TVFavoriteStatusStore
    let getLastSyncUseCase: PGetLastSyncUseCase

    /// Set once `deleteFromThisAppleTV()` runs, so the badge and the menu
    /// update right away instead of waiting for `downloadStatus` to change.
    /// `play()` clears it again, since that is the only way to make the ROM
    /// downloaded once more.
    private var isDeleted = false

    @ObservationIgnored private var playTask: Task<Void, Never>?

    init(
        rom: Rom,
        getRomDetailsUseCase: GetRomDetailsUseCase,
        downloadQueueManager: TVDownloadQueueHandling,
        playbackHandler: TVRomPlaybackHandling,
        gameReadyCoordinator: TVGameReadyCoordinator,
        toggleRomFavoriteUseCase: ToggleRomFavoriteUseCase,
        localROMRepository: PLocalROMRepository,
        favoriteStatusStore: TVFavoriteStatusStore,
        getLastSyncUseCase: PGetLastSyncUseCase
    ) {
        self.rom = rom
        self.getRomDetailsUseCase = getRomDetailsUseCase
        self.downloadQueueManager = downloadQueueManager
        self.playbackHandler = playbackHandler
        self.gameReadyCoordinator = gameReadyCoordinator
        self.toggleRomFavoriteUseCase = toggleRomFavoriteUseCase
        self.localROMRepository = localROMRepository
        self.favoriteStatusStore = favoriteStatusStore
        self.getLastSyncUseCase = getLastSyncUseCase
    }

    var isFavourite: Bool {
        favoriteStatusStore.isFavourite(rom.id, serverValue: details?.isFavourite ?? rom.isFavourite)
    }

    var actions: [TVGameAction] {
        TVGameAction.available(isFavourite: isFavourite, canDelete: isDownloaded)
    }

    func toggleFavourite() {
        let newValue = !isFavourite
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.toggleRomFavoriteUseCase.execute(romId: self.rom.id, isFavorite: newValue)
                self.favoriteStatusStore.setFavourite(self.rom.id, isFavourite: newValue)
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func deleteFromThisAppleTV() {
        guard let downloaded = try? localROMRepository.getDownloadedROM(byId: rom.id) else { return }
        try? localROMRepository.deleteDownloadedROM(downloaded)
        isDeleted = true
    }

    var isRedownloading: Bool {
        gameReadyCoordinator.isRedownloading(romId: rom.id)
    }

    var redownloadStatus: DownloadTask.Status? {
        gameReadyCoordinator.downloadStatus(forRomId: rom.id)
    }

    var redownloadFailureMessage: String? {
        gameReadyCoordinator.redownloadFailure(forRomId: rom.id)
    }

    func cancelRedownload() {
        gameReadyCoordinator.cancelRedownload(romId: rom.id)
    }

    func dismissRedownloadFailure() {
        gameReadyCoordinator.dismissRedownloadFailure(romId: rom.id)
    }

    var downloadStatus: DownloadTask.Status? {
        downloadQueueManager.status(forRomId: rom.id)
    }

    /// Both read `downloadStatus` first, only so a view showing them is
    /// redrawn the moment a download finishes.
    var isDownloaded: Bool {
        _ = downloadStatus
        return !isDeleted && playbackHandler.isDownloaded(rom: rom)
    }

    var canPlay: Bool {
        _ = downloadStatus
        return !isDeleted && playbackHandler.canPlay(rom: rom)
    }

    /// The server lists the ROM but has no file for it, so a download could
    /// only fail. Unknown until the details have loaded.
    var isMissingFromServer: Bool {
        details?.isMissingFromServer == true
    }

    /// Why the latest download of this ROM failed. Without it a failure looks
    /// like the download never started.
    var downloadFailureMessage: String? {
        guard case .failed(let message) = downloadStatus else { return nil }
        return message
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        do {
            details = try await getRomDetailsUseCase.execute(romId: rom.id)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    /// Plays this ROM, redownloading it first if its files are gone. The
    /// single action behind every button the screen shows: a core but no
    /// file yet enqueues and waits, a missing server file does nothing.
    func play() {
        guard !isMissingFromServer else { return }
        errorMessage = nil
        isDeleted = false
        playTask?.cancel()
        playTask = Task { [weak self] in
            guard let self else { return }
            switch await self.gameReadyCoordinator.makeReady(rom: self.rom) {
            case .ready:
                do {
                    self.activePlayback = try await self.playbackHandler.makePlayback(rom: self.rom)
                } catch {
                    self.errorMessage = error.localizedDescription
                }
            case .failed:
                // Shown and dismissed through the overlay, via
                // `redownloadFailureMessage` and `dismissRedownloadFailure()`.
                break
            case .cancelled:
                break
            }
        }
    }

    func endPlayback() {
        activePlayback = nil
    }
}
