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
    var romName: String = ""
    var romCoverURL: URL? = nil
    let core: LibretroCore
    /// Save-state slot to load once the game runs, `nil` to start fresh.
    let resumeSlot: Int?
    let cloudSync: CloudSaveSyncService?
    let sharesStatesWithIPhone: Bool
    let controllerProfilePreference: PControllerProfilePreference?
    var ps1ResolutionPreference: PPS1ResolutionPreference? = nil
    var picturePreference: PPicturePreference? = nil
    var rewindPreference: PRewindPreference? = nil
    var speedHotkeysPreference: PSpeedHotkeysPreference? = nil
    var selectButtonPreference: PSelectButtonPreference? = nil
    var controlsHintPreference: PControlsHintPreference? = nil
    var analogSticksPreference: PAnalogSticksPreference? = nil
    var rumblePreference: PRumblePreference? = nil
    var manualRepository: PManualFileRepository? = nil
    /// `nil` for a game on a single disc.
    var discSource: PGameDiscSource? = nil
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
    /// A core for this ROM's platform ships with this build, regardless of
    /// whether the ROM itself is downloaded. Tells a redownload attempt apart
    /// from a platform that can never be played here.
    func hasCore(rom: Rom) -> Bool
    /// Syncs missing BIOS from the server before building the playback, then
    /// fails with `.biosMissing` if the platform still can't boot.
    func makePlayback(rom: Rom, resumeSlot: Int?) async throws -> TVPlayback
    /// The core this device would play `rom` with, as a save-state scope for
    /// `TVGameDataLoader`. `nil` when no core ships for its platform.
    func stateScope(for rom: Rom) -> StateCoreScope?
    /// File extensions the core for `rom` can load, archives included. `nil`
    /// when no core ships for its platform.
    func playableExtensions(for rom: Rom) -> Set<String>?
}

extension TVRomPlaybackHandling {
    func makePlayback(rom: Rom) async throws -> TVPlayback {
        try await makePlayback(rom: rom, resumeSlot: nil)
    }
}
