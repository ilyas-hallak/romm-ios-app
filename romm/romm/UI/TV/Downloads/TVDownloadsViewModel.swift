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
}

extension DownloadQueueManager: TVDownloadQueueHandling {}

@Observable
@MainActor
final class TVDownloadsViewModel {
    private(set) var downloadedROMs: [DownloadedROM] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    var activePlayback: TVPlayback?

    let getLastSyncUseCase: PGetLastSyncUseCase

    private let localROMRepository: PLocalROMRepository
    private let downloadQueueManager: TVDownloadQueueHandling
    private let localDeviceManager: LocalDeviceManager
    private let playbackHandler: TVRomPlaybackHandling
    private let gameReadyCoordinator: TVGameReadyCoordinator

    @ObservationIgnored private var playTask: Task<Void, Never>?

    init(
        localROMRepository: PLocalROMRepository,
        downloadQueueManager: TVDownloadQueueHandling,
        localDeviceManager: LocalDeviceManager,
        playbackHandler: TVRomPlaybackHandling,
        gameReadyCoordinator: TVGameReadyCoordinator,
        getLastSyncUseCase: PGetLastSyncUseCase
    ) {
        self.localROMRepository = localROMRepository
        self.downloadQueueManager = downloadQueueManager
        self.localDeviceManager = localDeviceManager
        self.playbackHandler = playbackHandler
        self.gameReadyCoordinator = gameReadyCoordinator
        self.getLastSyncUseCase = getLastSyncUseCase
    }

    func isRedownloading(romId: Int) -> Bool {
        gameReadyCoordinator.isRedownloading(romId: romId)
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
        let rom = downloadedROM.toRom()

        playTask?.cancel()
        playTask = Task { [weak self] in
            guard let self else { return }
            switch await self.gameReadyCoordinator.makeReady(rom: rom) {
            case .ready:
                await self.startPlayback(rom: rom)
                // The redownload may have changed the ROM's files on disk.
                await self.load()
            case .failed(let message):
                self.errorMessage = message
            case .cancelled:
                break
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
