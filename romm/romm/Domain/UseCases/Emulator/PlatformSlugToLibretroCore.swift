import Foundation

enum LibretroCore: String, Codable, Sendable {
    case pcsxRearmed = "pcsx_rearmed"
    case beetlePCEFast = "beetle_pce_fast"
    case genesisPlusGX = "genesis_plus_gx"
    case flycast = "flycast"
    case ppsspp = "ppsspp"
    /// tvOS-only: iOS plays GB/GBC through GBCDeltaCore, tvOS has no DeltaCore at all.
    case gambatte = "gambatte"
    /// tvOS-only, see `docs/tvos-durchstich.md` and `Vendor/Libretro/README.md` for
    /// why fceumm was picked over nestopia.
    case fceumm = "fceumm"
    /// tvOS-only: iOS plays SNES through SNESDeltaCore.
    case snes9x = "snes9x"
    /// tvOS-only. iOS plays GBA through GBADeltaCore (VBA-M), not mGBA; save
    /// states are not interchangeable between the two, by design (see
    /// `Vendor/Libretro/README.md`).
    case mgba = "mgba"
    /// tvOS-only. NGP/NGPC have no iOS DeltaCore.
    case mednafenNGP = "mednafen_ngp"
    /// tvOS-only. WonderSwan/Color have no iOS DeltaCore.
    case mednafenWSwan = "mednafen_wswan"
    /// tvOS-only. Atari 2600 has no iOS DeltaCore.
    case stella = "stella"
    /// tvOS-only. Atari 7800 has no iOS DeltaCore.
    case prosystem = "prosystem"
    /// tvOS-only. Atari Lynx has no iOS DeltaCore, needs `lynxboot.img`.
    case handy = "handy"
    /// tvOS-only and experimental, behind a setting. iOS plays N64 through
    /// N64DeltaCore. Built from source by `tools/build-mupen64plus.sh`.
    case mupen64plusNext = "mupen64plus_next"
    // Zukünftig: case beetlePsx, ...

    var dylibName: String {
        #if os(tvOS)
        "\(libraryName)_libretro_tvos"
        #else
        "\(libraryName)_libretro_ios"
        #endif
    }

    /// The core's name on the libretro buildbot, without platform suffix.
    private var libraryName: String {
        switch self {
        case .pcsxRearmed: return "pcsx_rearmed"
        case .beetlePCEFast: return "mednafen_pce_fast"
        case .genesisPlusGX: return "genesis_plus_gx"
        case .flycast: return "flycast"
        case .ppsspp: return "ppsspp"
        case .gambatte: return "gambatte"
        case .fceumm: return "fceumm"
        case .snes9x: return "snes9x"
        case .mgba: return "mgba"
        case .mednafenNGP: return "mednafen_ngp"
        case .mednafenWSwan: return "mednafen_wswan"
        case .stella: return "stella"
        case .prosystem: return "prosystem"
        case .handy: return "handy"
        case .mupen64plusNext: return "mupen64plus_next"
        }
    }

    var displayName: String {
        switch self {
        case .pcsxRearmed: return "PlayStation (PCSX ReARMed)"
        case .beetlePCEFast: return "PC Engine / TurboGrafx-16 (Beetle PCE FAST)"
        case .genesisPlusGX: return "Sega Mega Drive / Master System / Game Gear / CD (Genesis Plus GX)"
        case .flycast: return "Sega Dreamcast (Flycast)"
        case .ppsspp: return "PlayStation Portable (PPSSPP)"
        case .gambatte: return "Game Boy / Game Boy Color (Gambatte)"
        case .fceumm: return "Nintendo Entertainment System (FCEUmm)"
        case .snes9x: return "Super Nintendo (Snes9x)"
        case .mgba: return "Game Boy Advance (mGBA)"
        case .mednafenNGP: return "Neo Geo Pocket / Color (Beetle NeoPop)"
        case .mednafenWSwan: return "WonderSwan / Color (Beetle Cygne)"
        case .stella: return "Atari 2600 (Stella)"
        case .prosystem: return "Atari 7800 (ProSystem)"
        case .handy: return "Atari Lynx (Handy)"
        case .mupen64plusNext: return "Nintendo 64 (Mupen64Plus-Next)"
        }
    }

    /// Whether this core can run the rewind buffer (see
    /// `LibretroSession+Rewind.swift`). True for every 2D core, including
    /// PS1 where rewind first shipped; false for PPSSPP (PSP states are
    /// large and the core is already the heaviest to run), Flycast
    /// (Dreamcast, same reasons plus GPU state) and Mupen64Plus-Next (N64,
    /// large dynarec state). No `default:` here on purpose: a future core
    /// with a large state (another 3D system, say) must not get rewind for
    /// free just by being added, the compiler should force a decision.
    var supportsRewind: Bool {
        switch self {
        case .pcsxRearmed, .beetlePCEFast, .genesisPlusGX, .gambatte, .fceumm,
             .snes9x, .mgba, .mednafenNGP, .mednafenWSwan, .stella, .prosystem, .handy:
            return true
        case .ppsspp, .flycast, .mupen64plusNext:
            return false
        }
    }

    /// Whether the iPhone app ships this core. The others are in the Apple TV
    /// app only. No `default:`, so a new core forces the decision.
    var shipsOnIPhone: Bool {
        switch self {
        case .pcsxRearmed, .beetlePCEFast, .genesisPlusGX, .flycast, .ppsspp:
            return true
        case .gambatte, .fceumm, .snes9x, .mgba, .mednafenNGP, .mednafenWSwan,
             .stella, .prosystem, .handy, .mupen64plusNext:
            return false
        }
    }

    var allowedExtensions: Set<String> {
        switch self {
        case .pcsxRearmed:
            return ["bin", "cue", "iso", "img", "mdf", "pbp", "chd", "ecm", "m3u", "toc"]
        case .beetlePCEFast:
            // HuCard (.pce/.sgx) plus CD image formats (SuperGrafx via .sgx).
            // NOTE: never list "zip"/"7z" here — the resolver must EXTRACT archives
            // and hand the inner ROM to the core, not the archive itself.
            return ["pce", "sgx", "cue", "ccd", "chd", "iso", "img", "bin", "m3u", "toc"]
        case .genesisPlusGX:
            // Master System (.sms), Game Gear (.gg), SG-1000 (.sg), Genesis/MD carts
            // (.md/.gen/.smd/.bin) and Sega CD images (.cue/.iso/.chd). No archives.
            return ["sms", "gg", "sg", "md", "gen", "smd", "mdx", "bin",
                    "cue", "iso", "chd", "m3u", "toc"]
        case .flycast:
            // GD-ROM images (.chd/.gdi/.cdi) plus generic CD images. No archives.
            return ["chd", "gdi", "cdi", "cue", "bin", "iso", "m3u"]
        case .ppsspp:
            // UMD images (.iso/.cso), PBP homebrew/PSN dumps, CHD and raw ELF.
            // No archives — the resolver hands the extracted ROM to the core.
            return ["iso", "cso", "pbp", "chd", "elf"]
        case .gambatte:
            return ["gb", "gbc", "sgb"]
        case .fceumm:
            return ["nes", "fds", "unf", "unif"]
        case .snes9x:
            return ["sfc", "smc", "swc", "fig"]
        case .mgba:
            return ["gba", "srl"]
        case .mednafenNGP:
            return ["ngp", "ngc", "ngpc"]
        case .mednafenWSwan:
            return ["ws", "wsc"]
        case .stella:
            return ["a26", "bin"]
        case .prosystem:
            return ["a78", "bin"]
        case .handy:
            return ["lnx"]
        case .mupen64plusNext:
            return ["z64", "n64", "v64"]
        }
    }
}

enum PlatformSlugToLibretroCore {
    /// Sega CD specifically, not the cartridge systems Genesis Plus GX also
    /// covers without any BIOS (Genesis, Master System, Game Gear, SG-1000).
    static func isSegaCDSlug(_ slug: String) -> Bool {
        let s = slug.lowercased()
        return s == "segacd" || s == "sega-cd" || s == "mega-cd" || s == "megacd"
            || s == "sega-cd-32x" || s.contains("sega cd") || s.contains("mega cd")
    }

    /// PC Engine CD specifically, not the HuCard formats Beetle PCE FAST also
    /// covers without any BIOS.
    static func isPCECDSlug(_ slug: String) -> Bool {
        let s = slug.lowercased()
        return s == "pce-cd" || s == "pc-engine-cd" || s == "turbografx-cd"
    }

    /// The core this device's app can play the platform with. `map` also names
    /// cores that only ship on the other device.
    static func coreOnThisDevice(_ slug: String) -> LibretroCore? {
        #if os(tvOS)
        map(slug)
        #else
        map(slug).flatMap { $0.shipsOnIPhone ? $0 : nil }
        #endif
    }

    static func map(_ slug: String) -> LibretroCore? {
        let s = slug.lowercased()
        if s == "ps" || s == "ps1" || s == "psx" || s == "playstation"
            || s.contains("playstation 1") || s.contains("playstation-1")
            || s == "sony-playstation" {
            return .pcsxRearmed
        }
        if s == "pce" || s == "pc-engine" || s == "pcengine"
            || s == "tg16" || s == "tg-16" || s == "turbografx16" || s == "turbografx-16"
            || isPCECDSlug(s)
            || s == "sgx" || s == "supergrafx"
            || s.contains("turbografx") || s.contains("pc engine") || s.contains("pc-engine") {
            return .beetlePCEFast
        }
        // Genesis Plus GX covers every Sega system up to Mega Drive, including
        // Genesis/Mega Drive itself. Listing it here changes nothing where the
        // Delta cores are present, PlatformSlugToGameType is asked first in
        // LaunchEmulatorUseCase and keeps winning. It is what makes Mega Drive
        // playable at all in the App Store build, which has no GPGXDeltaCore.
        if s == "genesis-slash-megadrive" || s == "genesis" || s == "megadrive"
            || s == "mega-drive" || s == "sega-genesis" || s == "md" || s == "smd"
            || s.contains("mega drive") || s.contains("megadrive") || s.contains("genesis")
            || s == "sms" || s == "master-system" || s == "sega-master-system"
            || s == "mark-iii" || s.contains("master system")
            || s == "gamegear" || s == "game-gear" || s == "gg" || s.contains("game gear")
            || s == "sg1000" || s == "sg-1000" || s.contains("sg-1000")
            || isSegaCDSlug(s) {
            return .genesisPlusGX
        }
        if s == "dc" || s == "dreamcast" || s == "sega-dreamcast" || s == "segadc"
            || s.contains("dreamcast") {
            return .flycast
        }
        // GB/GBC, NES and SNES only ever reach this map on tvOS: on iOS
        // `PlatformSlugToGameType` wins first and routes them to DeltaCore, so
        // adding them here changes nothing for existing iOS users.
        // Before Game Boy: "game boy advance" also contains "game boy".
        if s == "gba" || s.contains("game boy advance") {
            return .mgba
        }
        if s == "gbc" || s == "gb" || s == "sgb" || s.contains("game boy color")
            || s.contains("gameboy color") || s == "game-boy" || s == "gameboy"
            || s.contains("game boy") {
            return .gambatte
        }
        if s == "nes" || s == "famicom" || s == "fds" || s.contains("nintendo entertainment system")
            || s.contains("famicom") {
            return .fceumm
        }
        if s == "snes" || s == "super-nes" || s.contains("super nintendo") || s.contains("super-nes") {
            return .snes9x
        }
        // Must stay after the PS1 branch: none of its patterns match "psp" or
        // "playstation-portable", so the order is only about keeping the more
        // specific PlayStation checks first.
        if Platform.isPSP(slug: s) {
            return .ppsspp
        }
        // tvOS-only platforms below, `coreOnThisDevice` leaves them out on iOS.
        if s == "neo-geo-pocket" || s == "neo-geo-pocket-color" || s == "ngp" || s == "ngpc"
            || s.contains("neo geo pocket") {
            return .mednafenNGP
        }
        if s == "wonderswan" || s == "wonderswan-color" || s == "wswan" || s == "wsc"
            || s.contains("wonderswan") {
            return .mednafenWSwan
        }
        if s == "atari2600" || s == "atari-2600" || s.contains("atari 2600") || s.contains("atari-2600") {
            return .stella
        }
        if s == "atari7800" || s == "atari-7800" || s.contains("atari 7800") || s.contains("atari-7800") {
            return .prosystem
        }
        // "camputers-lynx" is an unrelated British home computer, not the handheld.
        if s == "lynx" || s == "atari-lynx" || s.contains("atari lynx") {
            return .handy
        }
        #if os(tvOS)
        // tvOS only: on iOS N64 belongs to N64DeltaCore, and the App Store
        // build must not route it to a core it does not ship.
        if s == "n64" || s == "nintendo-64" || s.contains("nintendo 64") {
            return .mupen64plusNext
        }
        #endif
        return nil
    }
}
