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

    private let getRomDetailsUseCase: GetRomDetailsUseCase
    let downloadQueueManager: DownloadQueueManager
    private let playbackHandler: TVRomPlaybackHandling

    init(
        rom: Rom,
        getRomDetailsUseCase: GetRomDetailsUseCase,
        downloadQueueManager: DownloadQueueManager,
        playbackHandler: TVRomPlaybackHandling
    ) {
        self.rom = rom
        self.getRomDetailsUseCase = getRomDetailsUseCase
        self.downloadQueueManager = downloadQueueManager
        self.playbackHandler = playbackHandler
    }

    var downloadStatus: DownloadTask.Status? {
        downloadQueueManager.status(forRomId: rom.id)
    }

    var canPlay: Bool {
        playbackHandler.canPlay(rom: rom)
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
        downloadQueueManager.enqueue(rom: rom)
    }

    func play() {
        playbackHandler.play(rom: rom)
    }
}
