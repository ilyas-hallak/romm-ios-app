import Foundation

/// The server save states one device may load for a ROM, and the file name it
/// writes its own under.
///
/// iPhone and Apple TV can run different cores for the same platform
/// (DeltaCore against libretro), and a state only loads in the core that wrote
/// it. So every upload carries the core's `emulator` tag, and a state another
/// of this app's cores wrote is left alone. Untagged states and states from
/// other clients, such as the web player, are kept as before.
struct StateCoreScope: Equatable, Sendable {
    /// Sent as `emulator` with every upload.
    let emulatorTag: String
    /// Part of the slot file name, so two cores never write the same server
    /// row: RomM 5.5 keeps one state row per ROM and file name. `nil` keeps
    /// the plain `slotN.state` the iPhone has always written.
    let fileNameQualifier: String?

    static let deltaCore = StateCoreScope(emulatorTag: "delta-ios", fileNameQualifier: nil)

    #if !APP_STORE
    static func libretro(_ core: LibretroCore) -> StateCoreScope {
        #if os(tvOS)
        StateCoreScope(emulatorTag: "libretro-\(core.dylibName)", fileNameQualifier: core.rawValue)
        #else
        StateCoreScope(emulatorTag: "libretro-\(core.dylibName)", fileNameQualifier: nil)
        #endif
    }
    #endif

    /// The scope of the core this device plays a platform with, `nil` when
    /// it has none.
    static func forPlatform(slug: String?) -> StateCoreScope? {
        guard let slug else { return nil }
        #if !os(tvOS)
        if PlatformSlugToGameType.map(slug) != nil { return .deltaCore }
        #endif
        #if APP_STORE
        return nil
        #else
        return PlatformSlugToLibretroCore.coreOnThisDevice(slug).map(libretro)
        #endif
    }

    #if !APP_STORE
    /// Whether the iPhone plays this platform with the same libretro core,
    /// so the Apple TV can load its states. DeltaCore always wins there.
    static func iPhoneSharesStates(platformSlug: String?, with core: LibretroCore) -> Bool {
        guard let platformSlug, PlatformSlugToGameType.map(platformSlug) == nil else { return false }
        return core.shipsOnIPhone && PlatformSlugToLibretroCore.map(platformSlug) == core
    }
    #endif

    func fileName(slot: Int) -> String {
        StateSlots.fileName(slot: slot, qualifier: fileNameQualifier)
    }

    /// What RomM calls the emulators it streams with. They write formats no
    /// core in this app reads. RetroArch, PPSSPP and Flycast are missing on
    /// purpose, states of other clients carry the same names.
    private static let streamingEmulators: Set<String> = [
        "azahar", "cemu", "dolphin", "duckstation", "eden", "pcsx2", "rpcs3", "shadps4", "xemu", "xenia"
    ]

    func accepts(stateTaggedWith tag: String?) -> Bool {
        if let tag, Self.streamingEmulators.contains(tag.lowercased()) { return false }
        guard let theirs = Self.appCore(ofTag: tag) else { return true }
        return theirs == Self.appCore(ofTag: emulatorTag)
    }

    /// The core behind one of this app's own tags. The platform suffix is
    /// dropped, so the iPhone and Apple TV builds of one libretro core count
    /// as the same core. `nil` for no tag or a tag another client wrote.
    static func appCore(ofTag tag: String?) -> String? {
        guard let tag else { return nil }
        if tag == deltaCore.emulatorTag { return tag }
        let prefix = "libretro-"
        guard tag.hasPrefix(prefix) else { return nil }
        var core = Substring(tag.dropFirst(prefix.count))
        for suffix in ["_libretro_ios", "_libretro_tvos"] where core.hasSuffix(suffix) {
            core = core.dropLast(suffix.count)
        }
        return core.isEmpty ? nil : String(core)
    }
}
