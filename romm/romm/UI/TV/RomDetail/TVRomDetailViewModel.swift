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

    /// Save states and saves for the Game Data section, newest first.
    private(set) var stateEntries: [TVStateEntry] = []
    private(set) var saveEntries: [TVSaveEntry] = []
    private(set) var isLoadingGameData = false
    /// Set once the server listing itself failed (e.g. offline), so the
    /// screen can say the list above is local-only.
    private(set) var isGameDataOffline = false
    /// Set while a chosen state that isn't local yet is being pulled down,
    /// so the screen can show a loading state on just that one entry.
    private(set) var resolvingStateId: Int?

    /// The newest state, for the hero's "Continue" button.
    var latestState: TVStateEntry? { stateEntries.first }

    private let getRomDetailsUseCase: GetRomDetailsUseCase
    private let downloadQueueManager: TVDownloadQueueHandling
    private let playbackHandler: TVRomPlaybackHandling
    private let gameReadyCoordinator: TVGameReadyCoordinator
    private let toggleRomFavoriteUseCase: ToggleRomFavoriteUseCase
    private let localROMRepository: PLocalROMRepository
    private let favoriteStatusStore: TVFavoriteStatusStore
    private let gameDataLoader: TVGameDataLoader
    let getLastSyncUseCase: PGetLastSyncUseCase
    let collectionMembership: TVCollectionMembership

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
        gameDataLoader: TVGameDataLoader,
        getLastSyncUseCase: PGetLastSyncUseCase,
        collectionMembership: TVCollectionMembership
    ) {
        self.rom = rom
        self.getRomDetailsUseCase = getRomDetailsUseCase
        self.downloadQueueManager = downloadQueueManager
        self.playbackHandler = playbackHandler
        self.gameReadyCoordinator = gameReadyCoordinator
        self.toggleRomFavoriteUseCase = toggleRomFavoriteUseCase
        self.localROMRepository = localROMRepository
        self.favoriteStatusStore = favoriteStatusStore
        self.gameDataLoader = gameDataLoader
        self.getLastSyncUseCase = getLastSyncUseCase
        self.collectionMembership = collectionMembership
    }

    var isFavourite: Bool {
        favoriteStatusStore.isFavourite(rom.id, serverValue: details?.isFavourite ?? rom.isFavourite)
    }

    /// The "…" menu's actions. Favourite has its own button next to Play
    /// here, so this menu only ever offers delete, and only once the game is
    /// on this Apple TV.
    var actions: [TVGameAction] {
        TVGameAction.available(isFavourite: isFavourite, canDelete: isDownloaded, includeFavourite: false)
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

    /// Loads the Game Data section: the server's save states and saves for
    /// this ROM, mixed with this device's local slots. Call again (e.g. on
    /// pull-to-refresh or returning to the screen) to pick up anything a
    /// session on another device just wrote.
    func loadGameData() async {
        isLoadingGameData = true
        let scope = playbackHandler.stateScope(for: rom)
        do {
            stateEntries = try await gameDataLoader.loadStates(romId: rom.id, scope: scope)
            isGameDataOffline = false
        } catch {
            stateEntries = gameDataLoader.localStatesOnly(romId: rom.id)
            isGameDataOffline = true
        }
        saveEntries = (try? await gameDataLoader.loadSaves(romId: rom.id)) ?? []
        isLoadingGameData = false
    }

    /// Starts this ROM from `entry`, pulling its save state down from the
    /// server first if this device doesn't have it locally yet. Ignored for
    /// an entry no core on this device can load.
    func playFromState(_ entry: TVStateEntry) {
        guard !isMissingFromServer, entry.isSelectable, let scope = playbackHandler.stateScope(for: rom) else { return }
        errorMessage = nil
        isDeleted = false
        playTask?.cancel()
        playTask = Task { [weak self] in
            guard let self else { return }
            self.resolvingStateId = entry.id
            let slot = await self.gameDataLoader.resolveSlotForLaunch(romId: self.rom.id, entry: entry, scope: scope)
            self.resolvingStateId = nil
            guard let slot else {
                self.errorMessage = String(localized: "Could not fetch this save state from the server.")
                return
            }
            switch await self.gameReadyCoordinator.makeReady(rom: self.rom) {
            case .ready:
                do {
                    self.activePlayback = try await self.playbackHandler.makePlayback(rom: self.rom, resumeSlot: slot)
                } catch {
                    self.errorMessage = error.localizedDescription
                }
            case .failed:
                break
            case .cancelled:
                break
            }
        }
    }
}
