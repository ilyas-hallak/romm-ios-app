import SwiftUI

@main
struct RommTVApp: App {
    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-CoreSpike") {
                CoreSpikeView()
                    .ignoresSafeArea()
            } else {
                HomePlaceholder()
            }
            #else
            HomePlaceholder()
            #endif
        }
    }
}

private struct HomePlaceholder: View {
    var body: some View {
        NavigationStack {
            VStack(spacing: 40) {
                Text("RomM")
                    .font(.title)
                #if DEBUG
                NavigationLink("Core Spike") {
                    CoreSpikeView()
                        .ignoresSafeArea()
                }
                NavigationLink("TV Player Spike") {
                    TVPlayerSpikeView()
                        .ignoresSafeArea()
                }
                #endif
            }
        }
    }
}

#if DEBUG
/// Debug proof of the full tvOS player (no touch overlay, pause menu,
/// controller-only), standing in for #260's not-yet-built "Play" hook. Plays
/// the first file in `<storage>/CoreSpike/`, same convention as
/// `CoreSpikeView`, through `TVLibretroPlayerView` instead of the raw core.
private struct TVPlayerSpikeView: View {
    @Environment(\.dismiss) private var dismiss
    private let core = LibretroCore.pcsxRearmed

    var body: some View {
        if let gameURL = Self.firstFile() {
            TVLibretroPlayerView(romFileURL: gameURL, romId: -1, core: core, onQuit: { dismiss() })
        } else {
            Text("No game in CoreSpike/").foregroundStyle(.white)
        }
    }

    private static func firstFile() -> URL? {
        let directory = DefaultFileSystemService.documentsDirectory()
            .appendingPathComponent("CoreSpike", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let files = try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )
        return files?.filter { $0.pathExtension != "srm" }.sorted { $0.path < $1.path }.first
    }
}
#endif
