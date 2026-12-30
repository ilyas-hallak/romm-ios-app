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
    /// The game this screen was opened for. Title, cover, metadata, favourite
    /// and collections stay with it, whichever variant is selected.
    let rom: Rom
    /// The file that Play, download, delete, saves and states apply to.
    private(set) var selectedRom: Rom
    /// Every file of this game, empty until loaded.
    private(set) var variants: [RomVariant] = []

    private(set) var details: RomDetails?
    /// `nil` for a game without RetroAchievements, and until they are loaded.
    private(set) var achievements: TVAchievements?
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    /// The running game, presented full screen while set.
    var activePlayback: TVPlayback?
    /// The streamed game, presented full screen while set.
    var activeStream: TVStreamGame? {
        didSet { streamingOffer?.isStreamOpen = activeStream != nil }
    }
    /// The open manual, presented full screen while set.
    var activeManual: TVManualReaderModel?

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
    private let getRomVariantsUseCase: GetRomVariantsUseCase
    private let downloadQueueManager: TVDownloadQueueHandling
    private let playbackHandler: TVRomPlaybackHandling
    private let gameReadyCoordinator: TVGameReadyCoordinator
    private let toggleRomFavoriteUseCase: ToggleRomFavoriteUseCase
    private let localROMRepository: PLocalROMRepository
    private let favoriteStatusStore: TVFavoriteStatusStore
    private let gameDataLoader: TVGameDataLoader
    let getLastSyncUseCase: PGetLastSyncUseCase
    let collectionMembership: TVCollectionMembership
    private let manualRepository: PManualFileRepository
    private let authRepository: PAuthRepository
    private let streamingOffer: TVStreamingOffer?

    /// Filled when `deleteFromThisAppleTV()` runs, so the badge and the menu
    /// update right away instead of waiting for `downloadStatus` to change.
    /// `play()` removes the ROM again, since that is the only way to make it
    /// downloaded once more.
    private var deletedRomIds: Set<Int> = []
    private var hasPickedVariant = false

    @ObservationIgnored private var playTask: Task<Void, Never>?

    init(
        rom: Rom,
        getRomDetailsUseCase: GetRomDetailsUseCase,
        getRomVariantsUseCase: GetRomVariantsUseCase,
        downloadQueueManager: TVDownloadQueueHandling,
        playbackHandler: TVRomPlaybackHandling,
        gameReadyCoordinator: TVGameReadyCoordinator,
        toggleRomFavoriteUseCase: ToggleRomFavoriteUseCase,
        localROMRepository: PLocalROMRepository,
        favoriteStatusStore: TVFavoriteStatusStore,
        gameDataLoader: TVGameDataLoader,
        getLastSyncUseCase: PGetLastSyncUseCase,
        collectionMembership: TVCollectionMembership,
        manualRepository: PManualFileRepository,
        authRepository: PAuthRepository,
        streamingOffer: TVStreamingOffer? = nil
    ) {
        self.rom = rom
        self.selectedRom = rom
        self.getRomDetailsUseCase = getRomDetailsUseCase
        self.getRomVariantsUseCase = getRomVariantsUseCase
        self.downloadQueueManager = downloadQueueManager
        self.playbackHandler = playbackHandler
        self.gameReadyCoordinator = gameReadyCoordinator
        self.toggleRomFavoriteUseCase = toggleRomFavoriteUseCase
        self.localROMRepository = localROMRepository
        self.favoriteStatusStore = favoriteStatusStore
        self.gameDataLoader = gameDataLoader
        self.getLastSyncUseCase = getLastSyncUseCase
        self.collectionMembership = collectionMembership
        self.manualRepository = manualRepository
        self.authRepository = authRepository
        self.streamingOffer = streamingOffer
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

    var hasManual: Bool { details?.pathManual?.isEmpty == false }

    func openManual() {
        activeManual = TVManualReaderModel(romId: rom.id, title: rom.name, repository: manualRepository)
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
        guard let downloaded = try? localROMRepository.getDownloadedROM(byId: selectedRom.id) else { return }
        try? localROMRepository.deleteDownloadedROM(downloaded)
        deletedRomIds.insert(downloaded.id)
        downloadQueueManager.remove(id: downloaded.id)
    }

    var isRedownloading: Bool {
        gameReadyCoordinator.isRedownloading(romId: selectedRom.id)
    }

    var redownloadStatus: DownloadTask.Status? {
        gameReadyCoordinator.downloadStatus(forRomId: selectedRom.id)
    }

    var redownloadFailureMessage: String? {
        gameReadyCoordinator.redownloadFailure(forRomId: selectedRom.id)
    }

    func cancelRedownload() {
        gameReadyCoordinator.cancelRedownload(romId: selectedRom.id)
    }

    func dismissRedownloadFailure() {
        gameReadyCoordinator.dismissRedownloadFailure(romId: selectedRom.id)
    }

    var downloadStatus: DownloadTask.Status? {
        downloadQueueManager.status(forRomId: selectedRom.id)
    }

    /// Both read `downloadStatus` first, only so a view showing them is
    /// redrawn the moment a download finishes.
    var isDownloaded: Bool {
        _ = downloadStatus
        return isOnThisAppleTV(selectedRom)
    }

    var canPlay: Bool {
        _ = downloadStatus
        return !deletedRomIds.contains(selectedRom.id) && playbackHandler.canPlay(rom: selectedRom)
    }

    /// The server lists the ROM but has no file for it, so a download could
    /// only fail.
    var isMissingFromServer: Bool {
        isMissingFromServer(selectedRom)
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
        // Known without a server, so the picker also works offline.
        if variants.isEmpty {
            show(getRomVariantsUseCase.downloaded(for: rom))
        }
        do {
            let details = try await getRomDetailsUseCase.execute(romId: rom.id)
            self.details = details
            await loadVariants(siblingIds: details.siblings.map(\.id))
            await loadAchievements(details: details)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func loadAchievements(details: RomDetails) async {
        guard details.hasRetroAchievements else { return }
        // The list shows right away, and also when the progress can't be loaded.
        if achievements == nil {
            achievements = TVAchievements(details: details, user: nil)
        }
        guard let user = try? await authRepository.getCurrentUser() else { return }
        achievements = TVAchievements(details: details, user: user)
    }

    /// Plays the selected variant, redownloading it first if its files are
    /// gone. The single action behind every button the screen shows: a core
    /// but no file yet enqueues and waits, a missing server file does nothing.
    func play() {
        guard canPlay || !isMissingFromServer else { return }
        let rom = selectedRom
        errorMessage = nil
        deletedRomIds.remove(rom.id)
        playTask?.cancel()
        resolvingStateId = nil
        playTask = Task { [weak self] in
            await self?.launch(rom)
        }
    }

    /// Where to offer the selected variant as a stream, nil for not at all.
    var streamPlacement: TVStreamingOffer.Placement? {
        guard !isMissingFromServer else { return nil }
        return streamingOffer?.placement(
            platformSlug: selectedRom.platformSlug, playsOnThisAppleTV: playbackHandler.hasCore(rom: selectedRom)
        )
    }

    func loadStreamingOffer() async {
        await streamingOffer?.refresh()
    }

    func stream() {
        guard streamPlacement != nil else { return }
        playTask?.cancel()
        resolvingStateId = nil
        activeStream = TVStreamGame(rom: selectedRom)
    }

    func endPlayback() {
        activePlayback = nil
    }

    /// Loads the Game Data section: the server's save states and saves for
    /// the selected variant, mixed with this device's local slots. Call again (e.g. on
    /// pull-to-refresh or returning to the screen) to pick up anything a
    /// session on another device just wrote.
    func loadGameData() async {
        let rom = selectedRom
        isLoadingGameData = true
        let scope = playbackHandler.stateScope(for: rom)
        let states: [TVStateEntry]
        var isOffline = false
        do {
            states = try await gameDataLoader.loadStates(romId: rom.id, scope: scope)
        } catch {
            states = gameDataLoader.localStatesOnly(romId: rom.id)
            isOffline = true
        }
        // Another variant may have been picked meanwhile, it has its own load.
        guard rom.id == selectedRom.id else { return }
        stateEntries = states
        isGameDataOffline = isOffline
        let saves = (try? await gameDataLoader.loadSaves(romId: rom.id)) ?? []
        guard rom.id == selectedRom.id else { return }
        saveEntries = saves
        isLoadingGameData = false
    }

    /// Starts the selected variant from `entry`, pulling its save state down from the
    /// server first if this device doesn't have it locally yet. Ignored for
    /// an entry no core on this device can load.
    func playFromState(_ entry: TVStateEntry) {
        let rom = selectedRom
        guard canPlay || !isMissingFromServer,
              entry.isSelectable,
              let scope = playbackHandler.stateScope(for: rom) else { return }
        errorMessage = nil
        deletedRomIds.remove(rom.id)
        playTask?.cancel()
        playTask = Task { [weak self] in
            guard let self else { return }
            self.resolvingStateId = entry.id
            let slot = await self.gameDataLoader.resolveSlotForLaunch(romId: rom.id, entry: entry, scope: scope)
            guard !Task.isCancelled else { return }
            self.resolvingStateId = nil
            guard let slot else {
                self.errorMessage = String(localized: "Could not fetch this save state from the server.")
                return
            }
            await self.launch(rom, resumeSlot: slot)
        }
    }

    /// A failed redownload is shown and dismissed through the overlay, via
    /// `redownloadFailureMessage` and `dismissRedownloadFailure()`.
    private func launch(_ rom: Rom, resumeSlot: Int? = nil) async {
        guard await gameReadyCoordinator.makeReady(rom: rom) == .ready, !Task.isCancelled else { return }
        do {
            let playback = try await playbackHandler.makePlayback(rom: rom, resumeSlot: resumeSlot)
            guard !Task.isCancelled else { return }
            activePlayback = playback
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Variants

extension TVRomDetailViewModel {
    /// One entry of the version menu.
    struct VariantOption: Identifiable {
        let variant: RomVariant
        let isSelected: Bool
        let isOnThisAppleTV: Bool
        let isMissingFromServer: Bool

        var id: Int { variant.id }
        /// Without a file here or on the server there is nothing to play.
        var isSelectable: Bool { isOnThisAppleTV || !isMissingFromServer }
    }

    var hasVariantChoice: Bool { variants.count > 1 }

    var selectedVariantLabel: String? {
        variants.first { $0.id == selectedRom.id }?.label
    }

    /// Names the variant too, so it is clear which one gets deleted or downloaded.
    var selectedTitle: String {
        guard hasVariantChoice, let selectedVariantLabel else { return selectedRom.name }
        return RomVariantLabel.title(name: selectedRom.name, label: selectedVariantLabel)
    }

    /// The opened ROM's size comes with its details, the list entry may lack it.
    var selectedSizeBytes: Int? {
        selectedRom.id == rom.id ? details?.sizeBytes ?? rom.sizeBytes : selectedRom.sizeBytes
    }

    var variantOptions: [VariantOption] {
        _ = downloadStatus
        // One look at the disk for the whole list, a game can have dozens of variants.
        let downloadedIds = Set(((try? localROMRepository.getAllDownloadedROMs()) ?? []).map(\.id))
        return variants.map { variant in
            VariantOption(
                variant: variant,
                isSelected: variant.id == selectedRom.id,
                isOnThisAppleTV: downloadedIds.contains(variant.id) && isOnThisAppleTV(variant.rom),
                isMissingFromServer: isMissingFromServer(variant.rom)
            )
        }
    }

    func selectVariant(id: Int) {
        guard id != selectedRom.id,
              let option = variantOptions.first(where: { $0.id == id }),
              option.isSelectable else { return }
        hasPickedVariant = true
        select(option.variant.rom)
    }

    private func loadVariants(siblingIds: [Int]) async {
        guard !siblingIds.isEmpty,
              let roms = try? await getRomVariantsUseCase.execute(rom: rom, siblingIds: siblingIds) else { return }
        show(roms)
    }

    private func show(_ roms: [Rom]) {
        variants = RomVariant.list(from: roms, playableExtensions: playbackHandler.playableExtensions(for: rom))
        if let current = variants.first(where: { $0.id == selectedRom.id }) {
            selectedRom = current.rom
        } else if !hasPickedVariant, playTask == nil,
                  let first = variantOptions.first(where: \.isSelectable) {
            // The opened entry is no game itself, for example a disc list.
            select(first.variant.rom)
        }
    }

    private func select(_ rom: Rom) {
        playTask?.cancel()
        selectedRom = rom
        errorMessage = nil
        resolvingStateId = nil
        stateEntries = []
        saveEntries = []
        isGameDataOffline = false
    }

    private func isOnThisAppleTV(_ rom: Rom) -> Bool {
        !deletedRomIds.contains(rom.id) && playbackHandler.isDownloaded(rom: rom)
    }

    private func isMissingFromServer(_ rom: Rom) -> Bool {
        // The opened ROM can come from a cache, only its details are reliable.
        rom.id == self.rom.id ? details?.isMissingFromServer == true : !rom.isPlayable
    }
}
