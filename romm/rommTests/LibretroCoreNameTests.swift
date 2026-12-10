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
    ])
    func dylibNameMatchesTheIOSFramework(core: LibretroCore, expected: String) {
        #expect(core.dylibName == expected)
    }
}
