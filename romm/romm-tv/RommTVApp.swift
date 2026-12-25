import SwiftUI

@main
struct RommTVApp: App {
    @UIApplicationDelegateAdaptor(RommTVAppDelegate.self) private var appDelegate

    init() {
        LegacyURLCacheCleanup().run()
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-CoreSpike") {
                CoreSpikeView()
                    .ignoresSafeArea()
            } else if let rawCore = ProcessInfo.processInfo.environment["TVPLAYERSPIKE_CORE"],
                      let core = LibretroCore(rawValue: rawCore) {
                // Scripted per-core pass, launched headless via
                // `simctl launch -e TVPLAYERSPIKE_CORE=<rawValue>`, no remote
                // navigation needed.
                TVPlayerSpikeView(core: core)
                    .ignoresSafeArea()
            } else {
                TVRootView()
            }
            #else
            TVRootView()
            #endif
        }
    }
}

#if DEBUG
/// Debug proof of the full tvOS player (no touch overlay, pause menu,
/// controller-only), standing in for #260's not-yet-built "Play" hook. Plays
/// the first file in `<storage>/CoreSpike/<core.rawValue>/`, same convention
/// as `CoreSpikeView`, through `TVLibretroPlayerView` instead of the raw core.
private struct TVPlayerSpikeView: View {
    @Environment(\.dismiss) private var dismiss
    let core: LibretroCore

    /// Every tvOS core this spike can be pointed at, in the order the MVP
    /// list names them.
    static let allCores: [LibretroCore] = [
        .pcsxRearmed, .gambatte, .fceumm, .snes9x, .genesisPlusGX, .beetlePCEFast, .mgba,
        .mednafenNGP, .mednafenWSwan, .stella, .prosystem, .handy
    ]

    var body: some View {
        if let gameURL = Self.firstFile(core: core) {
            ZStack(alignment: .topLeading) {
                TVLibretroPlayerView(
                    playback: TVPlayback(
                        romFileURL: gameURL,
                        romId: -1,
                        core: core,
                        resumeSlot: nil,
                        cloudSync: nil,
                        sharesStatesWithIPhone: false,
                        controllerProfilePreference: nil
                    ),
                    onQuit: { dismiss() }
                )
                FrameRateOverlay()
            }
        } else {
            Text("No game in CoreSpike/\(core.rawValue)/").foregroundStyle(.white)
        }
    }

    private static func firstFile(core: LibretroCore) -> URL? {
        let directory = DefaultFileSystemService.documentsDirectory()
            .appendingPathComponent("CoreSpike", isDirectory: true)
            .appendingPathComponent(core.rawValue, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )
        return files?.filter { $0.pathExtension != "srm" }.sorted { $0.path < $1.path }.first
    }
}

/// Test-only fps readout, same frame-counting idea as `CoreSpikeViewController`.
/// Not part of the product UI, only ever shown in this DEBUG spike.
private struct FrameRateOverlay: View {
    @State private var fps: UInt64 = 0
    @State private var lastFrameCount: UInt64 = 0
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Text("~\(fps) fps")
            .font(.caption.monospaced())
            .padding(8)
            .background(.black.opacity(0.6))
            .foregroundStyle(.white)
            .padding(24)
            .onReceive(timer) { _ in
                let frames = LibretroFrontend.shared.frameCount
                fps = frames - lastFrameCount
                lastFrameCount = frames
                print("[TVPlayerSpike] ~\(fps) fps")
            }
    }
}
#endif
