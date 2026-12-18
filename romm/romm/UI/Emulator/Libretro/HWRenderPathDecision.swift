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

    /// A debug override always wins; without one, no Metal device means no
    /// zero-copy target can ever be built. `hwRenderSetupZeroCopyTarget` still
    /// has the final say: it can fail for other reasons (CVReturn error,
    /// incomplete FBO) and the caller falls back to `.readback` then too.
    static func initialBackend(hasMetalDevice: Bool, debugOverride: HWRenderBackend?) -> HWRenderBackend {
        debugOverride ?? (hasMetalDevice ? .zeroCopy : .readback)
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
