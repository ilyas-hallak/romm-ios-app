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
                #endif
            }
        }
    }
}
