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
    /// Save-state slot to load once the game runs, `nil` to start fresh.
    let resumeSlot: Int?
    let cloudSync: CloudSaveSyncService?
    let sharesStatesWithIPhone: Bool
    let faceButtonPreference: PGamepadFaceButtonPreference?
}

enum TVPlaybackError: LocalizedError {
    case noCore

    var errorDescription: String? {
        switch self {
        case .noCore: return String(localized: "This platform can't be played on Apple TV yet.")
        }
    }
}

@MainActor
protocol TVRomPlaybackHandling {
    /// Whether the ROM's files are on this device.
    func isDownloaded(rom: Rom) -> Bool
    /// Downloaded, and a core for its platform ships with this build.
    func canPlay(rom: Rom) -> Bool
    func makePlayback(rom: Rom, resumeSlot: Int?) throws -> TVPlayback
}

extension TVRomPlaybackHandling {
    func makePlayback(rom: Rom) throws -> TVPlayback {
        try makePlayback(rom: rom, resumeSlot: nil)
    }
}
