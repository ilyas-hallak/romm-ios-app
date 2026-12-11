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
                TVRootView()
            }
            #else
            TVRootView()
            #endif
        }
    }
}
