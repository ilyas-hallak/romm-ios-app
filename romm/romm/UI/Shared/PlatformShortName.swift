//
//  PlatformShortName.swift
//  romm
//

import Foundation

/// Resolves a compact platform name ("SNES", "PS1") from the server-provided
/// slug, so a row of platform cards reads as a uniform grid instead of
/// wrapping at wildly different widths for "Nintendo Entertainment System"
/// next to "GB".
///
/// Covers the mainstream consoles and computers a typical RomM library holds.
/// A slug with no entry falls back to the platform's own display name, which
/// keeps rare platforms correct even though their card may be wider.
enum PlatformShortName {
    private static let shortNames: [String: String] = [
        // Nintendo
        "nes": "NES", "famicom": "NES",
        "snes": "SNES", "sfam": "SNES", "snes_alt": "SNES",
        "super-nintendo": "SNES", "super-nes": "SNES",
        "n64": "N64", "64dd": "64DD",
        "gb": "GB", "game-boy": "GB", "gameboy": "GB",
        "gbc": "GBC",
        "gba": "GBA",
        "nds": "DS", "ds": "DS", "nintendo-ds": "DS",
        "nintendo-dsi": "DSi", "dsi": "DSi",
        "3ds": "3DS", "new-nintendo-3ds": "New 3DS",
        "ngc": "GameCube", "gamecube": "GameCube",
        "wii": "Wii",
        "wiiu": "Wii U",
        "switch": "Switch", "switch-console": "Switch",
        "switch2": "Switch 2", "switch-2": "Switch 2",
        "switch2-console": "Switch 2", "switch-2-console": "Switch 2",
        "virtualboy": "Virtual Boy", "vb": "VB",
        "fds": "FDS",
        "satellaview": "Satellaview",
        "pokemon-mini": "Poke Mini",

        // Sega
        "genesis": "MD", "md": "MD", "megadrive": "MD", "mega-drive": "MD", "smd": "MD",
        "sms": "SMS", "master-system": "SMS", "mastersystem": "SMS", "sega-master-system": "SMS",
        "gamegear": "GG", "game-gear": "GG", "gg": "GG",
        "segacd": "Sega CD", "sega-cd": "Sega CD", "mega-cd": "Sega CD", "megacd": "Sega CD",
        "segacd32": "Sega CD 32X",
        "sega32x": "32X", "32x": "32X",
        "saturn": "Saturn",
        "dc": "Dreamcast", "dreamcast": "Dreamcast", "segadc": "Dreamcast",
        "sega-pico": "Pico", "pico": "Pico",
        "atomiswave": "Atomiswave",

        // Sony
        "psx": "PS1", "ps": "PS1", "ps1": "PS1",
        "playstation": "PS1", "sony-playstation": "PS1",
        "ps2": "PS2", "ps3": "PS3", "ps4": "PS4", "ps5": "PS5",
        "psp": "PSP", "playstation-portable": "PSP", "sony-psp": "PSP",
        "psvita": "Vita",

        // Microsoft
        "xbox": "Xbox",
        "xbox360": "Xbox 360",
        "xboxone": "Xbox One",
        "series-x": "Series X", "series-x-s": "Series X/S",

        // Atari
        "atari2600": "2600",
        "atari5200": "5200",
        "atari7800": "7800",
        "atari800": "800", "atari8bit": "800",
        "atari-st": "ST",
        "jaguar": "Jaguar", "atari-jaguar-cd": "Jaguar CD",
        "lynx": "Lynx",

        // SNK / NEC
        "neogeoaes": "Neo Geo", "neogeomvs": "Neo Geo",
        "neocd": "Neo Geo CD", "neo-geo-cd": "Neo Geo CD",
        "ngp": "NGP", "neo-geo-pocket": "NGP",
        "ngpc": "NGPC", "neo-geo-pocket-color": "NGPC",
        "pce": "PCE", "tg16": "PCE", "turbografx": "PCE", "turbografx-16": "PCE",
        "pc-engine": "PCE", "turbografx-16-slash-pc-engine": "PCE",
        "pcecd": "PCE CD", "turbografx-cd": "PCE CD",
        "pc-engine-cd": "PCE CD", "pce-cd": "PCE CD",
        "supergrafx": "SGFX", "sgfx": "SGFX", "sgx": "SGFX",
        "pc-fx": "PC-FX",

        // Bandai / WonderSwan
        "ws": "WS", "wonderswan": "WS",
        "wsc": "WSC", "wonderswan-color": "WSC",

        // Home computers
        "c64": "C64",
        "amiga": "Amiga", "amiga1200": "Amiga",
        "amiga-cd32": "CD32",
        "msx": "MSX",
        "msx2": "MSX2",
        "zxs": "ZX Spectrum",
        "dos": "DOS",
        "win": "Windows",
        "acpc": "Amstrad CPC",
        "sharp-x68000": "X68000",
        "pc-9800-series": "PC-98",

        // Arcade
        "arcade": "Arcade",
        "mame": "Arcade", "mame2003": "Arcade", "mame2010": "Arcade", "mame2015": "Arcade",
        "fbneo": "Arcade", "fba2012": "Arcade",
        "cps1": "CPS1", "cps2": "CPS2", "cps3": "CPS3",

        // Other
        "3do": "3DO",
        "colecovision": "Coleco", "coleco": "Coleco",
        "intellivision": "Intelli",
        "vectrex": "Vectrex",
        "philips-cd-i": "CD-i",
        "odyssey-2": "Odyssey\u{00B2}", "videopac": "Odyssey\u{00B2}",
    ]

    /// `name` for a slug the table knows, `name` unchanged otherwise.
    static func shortName(forSlug slug: String, fallback name: String) -> String {
        let normalized = slug.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return shortNames[normalized] ?? name
    }
}
