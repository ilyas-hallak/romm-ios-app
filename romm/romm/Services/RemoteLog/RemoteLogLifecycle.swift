#if REMOTE_LOGS && canImport(UIKit)
import UIKit

/// Sends what is still waiting when the app goes to the background, before the
/// system suspends it.
@MainActor
enum RemoteLogLifecycle {
    static func start() {
        guard let shipper = RemoteLogShipper.shared else { return }
        NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { flushInBackground(shipper) }
        }
    }

    private static func flushInBackground(_ shipper: RemoteLogShipper) {
        let application = UIApplication.shared
        var task = UIBackgroundTaskIdentifier.invalid
        let end = {
            guard task != .invalid else { return }
            application.endBackgroundTask(task)
            task = .invalid
        }
        task = application.beginBackgroundTask(withName: "RemoteLogFlush") { end() }
        Task {
            await shipper.flush()
            end()
        }
    }
}
#endif
