import Foundation

/// Answers for the Mupen64Plus-Next core options.
///
/// This core reads a plain C global for every key the frontend leaves
/// unanswered, and several of those globals differ from the defaults its own
/// option table declares (MaxTxCacheSize stays 0 and crashes GLideN64 on the
/// first texture, astick-sensitivity stays 0 and the stick does nothing). So
/// every key gets an answer: a forced value where we need one, otherwise the
/// default the core declared through SET_VARIABLES.
enum Mupen64PlusCoreOptions {
    static let keyPrefix = "mupen64plus-"

    static let forced: [String: String] = [
        // No JIT entitlement. The cached interpreter emits no code, it only
        // caches decoded instructions in plain malloc'd memory.
        "mupen64plus-cpucore": "cached_interpreter",
        // The only RDP plugin with a GLES3 path we can serve.
        "mupen64plus-rdp-plugin": "gliden64",
        "mupen64plus-rsp-plugin": "hle",
        // Our GL context is current on the main thread only.
        "mupen64plus-ThreadedRenderer": "False",
        // Native resolution: a quarter of the declared 640x480 for the GPU
        // and for the per frame readback.
        "mupen64plus-43screensize": "320x240",
        "mupen64plus-aspect": "4:3",
        "mupen64plus-MaxTxCacheSize": "8000",
        // Unchanged frames arrive as a null frame and skip the readback.
        "mupen64plus-FrameDuping": "True"
    ]

    static func answer(for key: String, declaredDefaults: [String: String]) -> String? {
        guard key.hasPrefix(keyPrefix) else { return nil }
        return forced[key] ?? declaredDefaults[key]
    }

    /// The default in a SET_VARIABLES value, "Description; first|second",
    /// which by libretro convention is the first choice.
    static func declaredDefault(in value: String) -> String? {
        guard let separator = value.range(of: "; ") else { return nil }
        let choices = value[separator.upperBound...]
        let first = choices.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).first
        guard let first, !first.isEmpty else { return nil }
        return String(first)
    }
}
