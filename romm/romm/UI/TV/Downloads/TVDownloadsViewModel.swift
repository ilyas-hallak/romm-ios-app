//
//  TVDownloadsViewModel.swift
//  romm
//
//  What is actually on this Apple TV right now: the downloaded ROMs, the
//  storage they use, and the active download queue. tvOS can purge its cache
//  at any time, so a ROM that vanished from disk is not an error, it is
//  queued again and played once it lands.
//

import Foundation
import Observation

/// The slice of `DownloadQueueManager` the Downloads tab needs, so it can be
/// driven by a test double instead of the real background-transfer machinery.
@MainActor
protocol TVDownloadQueueHandling {
    var tasks: [DownloadTask] { get }
    func status(forRomId id: Int) -> DownloadTask.Status?
    func enqueue(rom: Rom)
    func cancel(id: Int)
}

extension DownloadQueueManager: TVDownloadQueueHandling {}

@Observable
@MainActor
final class TVDownloadsViewModel {
    private(set) var downloadedROMs: [DownloadedROM] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    var activePlayback: TVPlayback?
    /// The ROM `play(_:)` is currently making ready, so the screen can show
    /// the shared redownload overlay for it. Only one at a time: a second
    /// tap cancels the wait for the first.
    private(set) var redownloadingROM: DownloadedROM?

    let getLastSyncUseCase: PGetLastSyncUseCase

    private let localROMRepository: PLocalROMRepository
    private let downloadQueueManager: TVDownloadQueueHandling
    private let localDeviceManager: LocalDeviceManager
    private let playbackHandler: TVRomPlaybackHandling
    private let gameReadyCoordinator: TVGameReadyCoordinator
    private let toggleRomFavoriteUseCase: ToggleRomFavoriteUseCase
    private let favoriteStatusStore: TVFavoriteStatusStore

    @ObservationIgnored private var playTask: Task<Void, Never>?

    init(
        localROMRepository: PLocalROMRepository,
        downloadQueueManager: TVDownloadQueueHandling,
        localDeviceManager: LocalDeviceManager,
        playbackHandler: TVRomPlaybackHandling,
        gameReadyCoordinator: TVGameReadyCoordinator,
        toggleRomFavoriteUseCase: ToggleRomFavoriteUseCase,
        favoriteStatusStore: TVFavoriteStatusStore,
        getLastSyncUseCase: PGetLastSyncUseCase
    ) {
        self.localROMRepository = localROMRepository
        self.downloadQueueManager = downloadQueueManager
        self.localDeviceManager = localDeviceManager
        self.playbackHandler = playbackHandler
        self.gameReadyCoordinator = gameReadyCoordinator
        self.toggleRomFavoriteUseCase = toggleRomFavoriteUseCase
        self.favoriteStatusStore = favoriteStatusStore
        self.getLastSyncUseCase = getLastSyncUseCase
    }

    func isFavourite(_ rom: DownloadedROM) -> Bool {
        favoriteStatusStore.isFavourite(rom.id, serverValue: false)
    }

    func actions(for rom: DownloadedROM) -> [TVGameAction] {
        TVGameAction.available(isFavourite: isFavourite(rom), canDelete: true)
    }

    func toggleFavourite(for rom: DownloadedROM) {
        let newValue = !isFavourite(rom)
        Task { [weak self] in
            guard let self else { return }
            do {
                try await self.toggleRomFavoriteUseCase.execute(romId: rom.id, isFavorite: newValue)
                self.favoriteStatusStore.setFavourite(rom.id, isFavourite: newValue)
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }

    func isRedownloading(romId: Int) -> Bool {
        gameReadyCoordinator.isRedownloading(romId: romId)
    }

    var redownloadStatus: DownloadTask.Status? {
        guard let id = redownloadingROM?.id else { return nil }
        return gameReadyCoordinator.downloadStatus(forRomId: id)
    }

    var redownloadFailureMessage: String? {
        guard let id = redownloadingROM?.id else { return nil }
        return gameReadyCoordinator.redownloadFailure(forRomId: id)
    }

    func cancelRedownload() {
        guard let id = redownloadingROM?.id else { return }
        gameReadyCoordinator.cancelRedownload(romId: id)
    }

    func dismissRedownloadFailure() {
        guard let id = redownloadingROM?.id else { return }
        gameReadyCoordinator.dismissRedownloadFailure(romId: id)
        redownloadingROM = nil
    }

    var totalSizeFormatted: String {
        let totalBytes = downloadedROMs.reduce(Int64(0)) { $0 + $1.totalSizeBytes }
        return ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }

    var freeSpaceFormatted: String {
        localDeviceManager.availableStorageFormatted
    }

    var activeDownloads: [DownloadTask] {
        downloadQueueManager.tasks.filter(\.isActive)
    }

    var platformSections: [TVDownloadsPlatformSection] {
        TVDownloadsPlatformSection.make(from: downloadedROMs)
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        do {
            downloadedROMs = try localROMRepository.getAllDownloadedROMs()
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        } catch {
            errorMessage = error.localizedDescription
            downloadedROMs = []
        }
        isLoading = false
    }

    func delete(_ rom: DownloadedROM) {
        try? localROMRepository.deleteDownloadedROM(rom)
        downloadedROMs.removeAll { $0.id == rom.id }
    }

    func play(_ downloadedROM: DownloadedROM) {
        errorMessage = nil
        redownloadingROM = downloadedROM
        let rom = downloadedROM.toRom()

        playTask?.cancel()
        playTask = Task { [weak self] in
            guard let self else { return }
            switch await self.gameReadyCoordinator.makeReady(rom: rom) {
            case .ready:
                self.redownloadingROM = nil
                await self.startPlayback(rom: rom)
                // The redownload may have changed the ROM's files on disk.
                await self.load()
            case .failed:
                // Shown and dismissed through the overlay, via
                // `redownloadFailureMessage` and `dismissRedownloadFailure()`.
                break
            case .cancelled:
                self.redownloadingROM = nil
            }
        }
    }

    func endPlayback() {
        activePlayback = nil
    }

    private func startPlayback(rom: Rom) async {
        do {
            activePlayback = try await playbackHandler.makePlayback(rom: rom)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
