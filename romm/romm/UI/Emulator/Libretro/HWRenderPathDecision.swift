import Foundation

/// Which backend renders a HW-render core's frames: the IOSurface-backed
/// zero-copy target, or the legacy glReadPixels fallback.
enum HWRenderBackend: Equatable {
    case zeroCopy
    case readback
}

/// Picks the HW-render backend to attempt, kept separate from
/// `LibretroFrontend` so the choice is testable without a GL context.
enum HWRenderPathDecision {

    /// Cores whose GL binding caches `get_current_framebuffer()` once at
    /// context-reset time instead of asking again every frame, so the
    /// zero-copy path's rotating FBOs break them: the core keeps drawing into
    /// the one buffer it cached, while two out of three presented frames show
    /// a buffer it never touched that run.
    ///
    /// Verified for `mupen64plus_next` against upstream mupen64plus-libretro-nx
    /// (commit referenced in `tools/build-mupen64plus.sh`): its glsm GL-state
    /// wrapper reads `hw_render.get_current_framebuffer()` exactly once, in
    /// the context-setup routine, and caches it as `default_framebuffer` for
    /// every later `glBindFramebuffer(GL_FRAMEBUFFER, 0)` (libretro-common/
    /// glsm/glsm.c). That is the one and only call site in the whole core.
    ///
    /// Keyed by `LibretroCore.rawValue`, not the type itself: this file also
    /// compiles into the App Store target, which drops `LibretroCore` and the
    /// whole Libretro subsystem along with it.
    private static let readbackOnlyCoreIdentifiers: Set<String> = ["mupen64plus_next"]

    /// A debug override always wins; without one, a core on
    /// `readbackOnlyCoreIdentifiers` always gets the readback path, and
    /// otherwise no Metal device means no zero-copy target can ever be built.
    /// `hwRenderSetupZeroCopyTarget` still has the final say: it can fail for
    /// other reasons (CVReturn error, incomplete FBO) and the caller falls
    /// back to `.readback` then too.
    static func initialBackend(hasMetalDevice: Bool, debugOverride: HWRenderBackend?, coreIdentifier: String? = nil) -> HWRenderBackend {
        if let debugOverride { return debugOverride }
        if let coreIdentifier, readbackOnlyCoreIdentifiers.contains(coreIdentifier) { return .readback }
        return hasMetalDevice ? .zeroCopy : .readback
    }

    #if DEBUG
    /// `ROMM_HW_RENDER_PATH=readback` or `=zerocopy` forces that path on a
    /// real device, where there is no Xcode UI to flip it. Debug-only: a
    /// bring-up diagnostic, not a user-facing setting.
    static func debugOverride(environment: [String: String]) -> HWRenderBackend? {
        switch environment["ROMM_HW_RENDER_PATH"] {
        case "readback": return .readback
        case "zerocopy": return .zeroCopy
        default: return nil
        }
    }
    #endif
}
