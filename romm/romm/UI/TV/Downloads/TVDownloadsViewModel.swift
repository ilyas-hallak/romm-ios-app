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
    /// Id of the ROM being fetched again because its files were removed from
    /// disk, so the grid can show "Downloading again…" on that one card.
    private(set) var reDownloadingRomId: Int?

    let getLastSyncUseCase: PGetLastSyncUseCase

    private let localROMRepository: PLocalROMRepository
    private let downloadQueueManager: TVDownloadQueueHandling
    private let localDeviceManager: LocalDeviceManager
    private let playbackHandler: TVRomPlaybackHandling

    @ObservationIgnored private var reDownloadTask: Task<Void, Never>?

    /// Poll cadence while waiting for a re-download to land.
    private static let redownloadPollInterval: Duration = .milliseconds(500)
    /// Gives up waiting after this long, rather than polling forever if the
    /// queue never reaches a final state.
    private static let redownloadTimeout: Duration = .seconds(180)

    init(
        localROMRepository: PLocalROMRepository,
        downloadQueueManager: TVDownloadQueueHandling,
        localDeviceManager: LocalDeviceManager,
        playbackHandler: TVRomPlaybackHandling,
        getLastSyncUseCase: PGetLastSyncUseCase
    ) {
        self.localROMRepository = localROMRepository
        self.downloadQueueManager = downloadQueueManager
        self.localDeviceManager = localDeviceManager
        self.playbackHandler = playbackHandler
        self.getLastSyncUseCase = getLastSyncUseCase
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

        if playbackHandler.canPlay(rom: rom) {
            startPlayback(rom: rom)
            return
        }

        guard !playbackHandler.isDownloaded(rom: rom) else {
            // Still on disk, just no core ships for this platform. Queuing
            // another download would never fix that.
            errorMessage = "This platform can't be played on Apple TV yet."
            return
        }

        reDownloadingRomId = downloadedROM.id
        downloadQueueManager.enqueue(rom: rom)
        waitForRedownload(of: rom)
    }

    func endPlayback() {
        activePlayback = nil
    }

    private func startPlayback(rom: Rom) {
        Task {
            do {
                activePlayback = try await playbackHandler.makePlayback(rom: rom)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func waitForRedownload(of rom: Rom) {
        reDownloadTask?.cancel()
        reDownloadTask = Task { [weak self] in
            guard let self else { return }
            let deadline = ContinuousClock.now + Self.redownloadTimeout

            while ContinuousClock.now < deadline {
                if Task.isCancelled { return }

                if self.playbackHandler.canPlay(rom: rom) {
                    self.reDownloadingRomId = nil
                    self.startPlayback(rom: rom)
                    await self.load()
                    return
                }

                switch self.downloadQueueManager.status(forRomId: rom.id) {
                case .failed(let message):
                    self.reDownloadingRomId = nil
                    self.errorMessage = message
                    return
                case .cancelled:
                    self.reDownloadingRomId = nil
                    self.errorMessage = "Downloading \(rom.name) was cancelled."
                    return
                default:
                    break
                }

                try? await Task.sleep(for: Self.redownloadPollInterval)
            }

            self.reDownloadingRomId = nil
            self.errorMessage = "Downloading \(rom.name) is taking longer than expected. Try again."
        }
    }
}
