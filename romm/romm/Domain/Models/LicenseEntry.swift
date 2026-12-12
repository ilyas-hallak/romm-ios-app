import Foundation

/// One attribution entry, shown on both the iPhone and the Apple TV so the
/// wording never drifts between the two.
struct LicenseEntry: Identifiable {
    let name: String
    let notice: String
    let url: String
    var id: String { name }
}

enum LicenseCatalog {
    static let emulatorEngines: [LicenseEntry] = [
        LicenseEntry(
            name: "DeltaCore & GBADeltaCore",
            notice: "© Riley Testut. Licensed under the AGPL-3.0 license.",
            url: "https://github.com/rileytestut/DeltaCore"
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
            url: "https://github.com/flyinghead/flycast"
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
                + "Distributed under its own non-commercial license.",
            url: "https://github.com/libretro/Genesis-Plus-GX"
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
