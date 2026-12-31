//
//  RommTVAppDelegate.swift
//  romm-tv
//

import UIKit

/// tvOS has no equivalent of the iPhone app's own `AppDelegate`, so without
/// this the download queue never reconciled with the background session and
/// `handleEventsForBackgroundURLSession` never ran, leaving interrupted jobs
/// stuck after a suspend. Mirrors `AppDelegate`'s download handling, minus the
/// iPhone-only lifecycle (screen blanking, external display, deep links) that
/// does not apply here.
final class RommTVAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        #if REMOTE_LOGS
        RemoteLogLifecycle.start()
        #endif
        Task { @MainActor in
            await TVDependencies.shared.downloadQueueManager.resumeInterruptedJobs()
        }
        return true
    }

    /// The system relaunches the app in the background purely to deliver the
    /// events of a background session, and faults it if the handler is not
    /// called once they have all been dealt with.
    func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        MainActor.assumeIsolated {
            let queue = TVDependencies.shared.downloadQueueManager
            guard queue.handlesBackgroundSession(identifier: identifier) else {
                Logger.data.warning("Background session events for unknown identifier: \(identifier)")
                completionHandler()
                return
            }
            queue.handleBackgroundSessionEvents(completionHandler: completionHandler)
        }
    }
}
