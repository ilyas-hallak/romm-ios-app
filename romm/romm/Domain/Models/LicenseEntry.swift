import Foundation

/// One attribution entry, shown on both the iPhone and the Apple TV so the
/// wording never drifts between the two. Not every core ships on both
/// platforms (DeltaCore is iPhone-only, several libretro cores are
/// tvOS-only), so each entry says which build it actually applies to.
struct LicenseEntry: Identifiable {
    enum Platforms {
        case iOS
        case tvOS
        case both
    }

    let name: String
    let notice: String
    let url: String
    var platforms: Platforms = .both
    var id: String { name }
}

enum LicenseCatalog {
    static let emulatorEngines: [LicenseEntry] = [
        LicenseEntry(
            name: "DeltaCore & GBADeltaCore",
            notice: "© Riley Testut. Licensed under the AGPL-3.0 license.",
            url: "https://github.com/rileytestut/DeltaCore",
            platforms: .iOS
        ),
    ]

    static let emulatorCores: [LicenseEntry] = [
        LicenseEntry(
            name: "PCSX ReARMed",
            notice: "© PCSX Team, PCSX-df Team, PCSX-Reloaded Team, Exophase and notaz. "
                + "Licensed under the GPL-2.0 license.",
            url: "https://github.com/libretro/pcsx_rearmed"
        ),
        LicenseEntry(
            name: "PPSSPP",
            notice: "© Henrik Rydgård and contributors. "
                + "Licensed under the GPL-2.0-or-later license.",
            url: "https://github.com/hrydgard/ppsspp"
        ),
        LicenseEntry(
            name: "Flycast",
            notice: "© the Flycast and reicast contributors. "
                + "Licensed under the GPL-2.0 license.",
            url: "https://github.com/flyinghead/flycast",
            platforms: .iOS
        ),
        LicenseEntry(
            name: "Beetle PC Engine Fast",
            notice: "© the Mednafen and libretro contributors. "
                + "Licensed under the GPL-2.0 license.",
            url: "https://github.com/libretro/beetle-pce-fast-libretro"
        ),
        LicenseEntry(
            name: "Genesis Plus GX",
            notice: "© 1998-2003 Charles MacDonald, © 2007-2026 Eke-Eke. "
                + "Portions © Nicola Salmoria and the MAME team. "
                + "Distributed under its own non-commercial license "
                + "(commercial use is not permitted).",
            url: "https://github.com/libretro/Genesis-Plus-GX"
        ),
        LicenseEntry(
            name: "FCEUmm",
            notice: "© CaH4e3 and the FCEUmm/libretro contributors. Licensed under the GPL-2.0 license.",
            url: "https://github.com/libretro/libretro-fceumm",
            platforms: .tvOS
        ),
        LicenseEntry(
            name: "Gambatte",
            notice: "© 2007 Sindre Aamås and the libretro contributors. Licensed under the GPL-2.0 license.",
            url: "https://github.com/libretro/gambatte-libretro",
            platforms: .tvOS
        ),
        LicenseEntry(
            name: "Snes9x",
            notice: "© the Snes9x team and contributors. "
                + "Distributed under its own non-commercial license "
                + "(commercial use is explicitly prohibited).",
            url: "https://github.com/libretro/snes9x",
            platforms: .tvOS
        ),
        LicenseEntry(
            name: "mGBA",
            notice: "© the mGBA project and contributors. Licensed under the MPL-2.0 license.",
            url: "https://github.com/libretro/mgba",
            platforms: .tvOS
        ),
        LicenseEntry(
            name: "ProSystem",
            notice: "© the ProSystem and libretro contributors. Licensed under the GPL-2.0 license.",
            url: "https://github.com/libretro/prosystem-libretro",
            platforms: .tvOS
        ),
        LicenseEntry(
            name: "Beetle NeoGeo Pocket",
            notice: "© the Mednafen and libretro contributors. Licensed under the GPL-2.0 license.",
            url: "https://github.com/libretro/beetle-ngp-libretro",
            platforms: .tvOS
        ),
        LicenseEntry(
            name: "Beetle WonderSwan",
            notice: "© the Mednafen and libretro contributors. Licensed under the GPL-2.0 license.",
            url: "https://github.com/libretro/beetle-wswan-libretro",
            platforms: .tvOS
        ),
        LicenseEntry(
            name: "Stella",
            notice: "© the Stella Team. Licensed under the GPL-2.0 license.",
            url: "https://github.com/stella-emu/stella",
            platforms: .tvOS
        ),
        LicenseEntry(
            name: "Handy",
            notice: "© K. Wilkins. Licensed under the zlib license.",
            url: "https://sourceforge.net/projects/handy/",
            platforms: .tvOS
        ),
        LicenseEntry(
            name: "Mupen64Plus-Next",
            notice: "© the Mupen64Plus, GLideN64 and libretro contributors. Licensed under the GPL-2.0 license.",
            url: "https://github.com/libretro/mupen64plus-libretro-nx",
            platforms: .tvOS
        ),
    ]

    static let libraries: [LicenseEntry] = [
        LicenseEntry(
            name: "ZIPFoundation",
            notice: "© 2017-2026 Thomas Zoechling. Licensed under the MIT license.",
            url: "https://github.com/weichsel/ZIPFoundation"
        ),
        LicenseEntry(
            name: "mft",
            notice: "© 2022-2025 Marcin Labenski. Licensed under the LGPL-2.1 license.",
            url: "https://github.com/mplpl/mft"
        ),
        LicenseEntry(
            name: "libssh",
            notice: "© the libssh authors. Licensed under the LGPL-2.1 license. Bundled inside mft.",
            url: "https://www.libssh.org"
        ),
        LicenseEntry(
            name: "OpenSSL",
            notice: "© the OpenSSL Project Authors. Licensed under the Apache-2.0 license. Bundled inside mft.",
            url: "https://www.openssl.org"
        ),
    ]
}
