import Foundation

/// Finds a libretro core's binary. Lookup order:
///   1. App bundle: `Frameworks/<dylibName>.framework/<dylibName>`
///   2. App bundle: `Frameworks/<dylibName>.dylib`
///   3. `Documents/LibretroCores/<dylibName>.dylib` (manual sideload via the Files app)
enum LibretroCoreLocator {
    static func path(for core: LibretroCore) -> String? {
        let name = core.dylibName
        let candidates = [
            Bundle.main.privateFrameworksURL?
                .appendingPathComponent("\(name).framework", isDirectory: true)
                .appendingPathComponent(name),
            Bundle.main.privateFrameworksURL?.appendingPathComponent("\(name).dylib"),
            DefaultFileSystemService.documentsDirectory()
                .appendingPathComponent("LibretroCores", isDirectory: true)
                .appendingPathComponent("\(name).dylib")
        ]
        return candidates.compactMap { $0 }.first { FileManager.default.fileExists(atPath: $0.path) }?.path
    }
}

/// Whether a core can actually be loaded in this build. The platform map
/// names cores, such as Flycast, that only ship for iOS.
protocol PLibretroCoreAvailability {
    func isAvailable(_ core: LibretroCore) -> Bool
}

struct BundledLibretroCoreAvailability: PLibretroCoreAvailability {
    func isAvailable(_ core: LibretroCore) -> Bool {
        LibretroCoreLocator.path(for: core) != nil
    }
}

/// Hides N64 until the player turns it on in Settings.
struct ExperimentalCoreAvailability: PLibretroCoreAvailability {
    let base: PLibretroCoreAvailability
    let n64Preference: PExperimentalN64Preference

    func isAvailable(_ core: LibretroCore) -> Bool {
        if core == .mupen64plusNext, !n64Preference.isEnabled { return false }
        return base.isAvailable(core)
    }
}
