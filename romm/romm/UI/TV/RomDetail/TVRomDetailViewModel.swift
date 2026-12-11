//
//  TVRomDetailViewModel.swift
//  romm
//
//  Cover, metadata and the Download / Play actions for one ROM.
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
    let getLastSyncUseCase: PGetLastSyncUseCase

    init(
        rom: Rom,
        getRomDetailsUseCase: GetRomDetailsUseCase,
        downloadQueueManager: TVDownloadQueueHandling,
        playbackHandler: TVRomPlaybackHandling,
        getLastSyncUseCase: PGetLastSyncUseCase
    ) {
        self.rom = rom
        self.getRomDetailsUseCase = getRomDetailsUseCase
        self.downloadQueueManager = downloadQueueManager
        self.playbackHandler = playbackHandler
        self.getLastSyncUseCase = getLastSyncUseCase
    }

    var downloadStatus: DownloadTask.Status? {
        downloadQueueManager.status(forRomId: rom.id)
    }

    /// Both read `downloadStatus` first, only so a view showing them is
    /// redrawn the moment a download finishes.
    var isDownloaded: Bool {
        _ = downloadStatus
        return playbackHandler.isDownloaded(rom: rom)
    }

    var canPlay: Bool {
        _ = downloadStatus
        return playbackHandler.canPlay(rom: rom)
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

    func download() {
        guard !isMissingFromServer else { return }
        downloadQueueManager.enqueue(rom: rom)
    }

    func play() {
        Task {
            do {
                activePlayback = try await playbackHandler.makePlayback(rom: rom)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func endPlayback() {
        activePlayback = nil
    }
}
