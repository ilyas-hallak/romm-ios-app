//
//  TVRomPlaybackHandling.swift
//  romm
//
//  The "Play" button's hook. #261 wires in the real tvOS player (core
//  selection, controller input); this type only has to exist so the ROM
//  detail screen can call it without depending on any player code.
//

import Foundation

protocol TVRomPlaybackHandling {
    /// Whether this build can currently play the ROM, so the detail screen
    /// knows whether to show the Play button at all.
    func canPlay(rom: Rom) -> Bool
    func play(rom: Rom)
}

/// Stands in until #261 lands. Reports every ROM as unplayable, so the
/// detail screen hides Play rather than offering a button that does nothing.
final class UnavailableTVRomPlaybackHandler: TVRomPlaybackHandling {
    func canPlay(rom: Rom) -> Bool { false }
    func play(rom: Rom) {
        Logger.ui.info("Play requested for ROM \(rom.id) before a tvOS player is wired up")
    }
}
