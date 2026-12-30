import AVFAudio
import UIKit

/// The sound output, which other apps wait for while a stream has it.
@MainActor
protocol PStreamAudioSession {
    /// Call once no player runs anymore.
    func giveBack() async
}

struct SystemStreamAudioSession: PStreamAudioSession {
    func giveBack() async {
        // Off the main thread, it can block for a while.
        await Task.detached {
            // Refused while the player's engine is still stopping.
            for _ in 0..<5 {
                do {
                    return try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                } catch {
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
        }.value
    }
}

/// Time to finish something after the player left the app.
@MainActor
protocol PBackgroundTime: AnyObject {
    /// In seconds, without end while the app is in the foreground.
    var remaining: Double { get }
    func begin()
    func end()
}

@MainActor
final class SystemBackgroundTime: PBackgroundTime {
    private var task = UIBackgroundTaskIdentifier.invalid

    var remaining: Double { UIApplication.shared.backgroundTimeRemaining }

    func begin() {
        end()
        task = UIApplication.shared.beginBackgroundTask(withName: "LeaveStream") { [weak self] in
            MainActor.assumeIsolated { self?.end() }
        }
    }

    func end() {
        guard task != .invalid else { return }
        UIApplication.shared.endBackgroundTask(task)
        task = .invalid
    }
}
