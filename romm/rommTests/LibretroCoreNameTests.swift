//
//  LibretroCoreNameTests.swift
//  rommTests
//
//  The names have to match the embedded frameworks exactly, a typo only shows
//  up as a core that fails to load at runtime.
//

import Testing
@testable import romm

struct LibretroCoreNameTests {
    @Test(arguments: [
        (LibretroCore.pcsxRearmed, "pcsx_rearmed_libretro_ios"),
        (.beetlePCEFast, "mednafen_pce_fast_libretro_ios"),
        (.genesisPlusGX, "genesis_plus_gx_libretro_ios"),
        (.flycast, "flycast_libretro_ios"),
        (.ppsspp, "ppsspp_libretro_ios"),
        // gambatte/fceumm/snes9x only ever load on tvOS, but the test target
        // builds for iOS, so this is the name they'd get there too, matching
        // dylibName's naming scheme rather than a shipped framework.
        (.gambatte, "gambatte_libretro_ios"),
        (.fceumm, "fceumm_libretro_ios"),
        (.snes9x, "snes9x_libretro_ios"),
        (.mgba, "mgba_libretro_ios"),
    ])
    func dylibNameMatchesTheIOSFramework(core: LibretroCore, expected: String) {
        #expect(core.dylibName == expected)
    }
}

struct PlatformSlugToLibretroCoreTVOnlyTests {
    @Test(arguments: [
        ("gb", LibretroCore.gambatte),
        ("gbc", .gambatte),
        ("game-boy", .gambatte),
        ("nes", .fceumm),
        ("famicom", .fceumm),
        ("snes", .snes9x),
        ("super-nes", .snes9x),
        ("gba", .mgba),
        ("game boy advance", .mgba),
    ])
    func mapsPlatformsThatOnlyExistAsDeltaCoreOnIOS(slug: String, expected: LibretroCore) {
        #expect(PlatformSlugToLibretroCore.map(slug) == expected)
    }
}
