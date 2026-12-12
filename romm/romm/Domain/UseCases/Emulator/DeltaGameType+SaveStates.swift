import Foundation

extension DeltaGameType {
    /// Whether this core can load a save state another emulator wrote.
    ///
    /// False only for Genesis: Genesis Plus GX (vendored from 2020) only
    /// checks the `GENPLUS-GX 1.7.5` signature and parses the rest of the
    /// buffer blindly, so a libretro/web-player state with the same
    /// signature but a different layout crashes the app (issue #296).
    var loadsStatesFromOtherEmulators: Bool { self != .genesis }
}
