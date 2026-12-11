//
//  TVRomPlaybackHandling.swift
//  romm
//
//  The ROM detail screen's "Play" hook, behind a protocol so the screen
//  never depends on player code.
//

import Foundation

/// Everything the tvOS player needs to start one game.
struct TVPlayback: Identifiable {
    let id = UUID()
    let romFileURL: URL
    let romId: Int
    let core: LibretroCore
    let cloudSync: CloudSaveSyncService?
    let sharesStatesWithIPhone: Bool
    let faceButtonPreference: PGamepadFaceButtonPreference?
}

enum TVPlaybackError: LocalizedError {
    case noCore
    case biosMissing(core: LibretroCore)

    var errorDescription: String? {
        switch self {
        case .noCore:
            return String(localized: "This platform can't be played on Apple TV yet.")
        case .biosMissing(let core):
            return String(localized: "BIOS missing on your RomM server. \(core.displayName) needs it to start.")
        }
    }
}

@MainActor
protocol TVRomPlaybackHandling {
    /// Whether the ROM's files are on this device.
    func isDownloaded(rom: Rom) -> Bool
    /// Downloaded, and a core for its platform ships with this build.
    func canPlay(rom: Rom) -> Bool
    /// Syncs missing BIOS from the server before building the playback, then
    /// fails with `.biosMissing` if the platform still can't boot.
    func makePlayback(rom: Rom) async throws -> TVPlayback
}
