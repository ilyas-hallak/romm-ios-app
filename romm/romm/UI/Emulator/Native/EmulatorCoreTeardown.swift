import Foundation

/// Ends a native core off the main thread. DeltaCore waits for a frame without
/// a timeout when it stops a core, and a core that never delivers one froze the
/// app until the watchdog killed it (0x8BADF00D). Such a core now only leaks.
struct EmulatorCoreTeardown {
    var queue = DispatchQueue(label: "de.ilyashallak.romm.emulatorCoreTeardown", qos: .userInitiated)
    var timeout: TimeInterval = 5
    var onTimeout: (TimeInterval) -> Void

    /// Runs `work` on the queue and `completion` back on the main thread. Both
    /// closures keep what they capture alive until the core is really gone.
    func run(_ work: @escaping () -> Void, then completion: @escaping () -> Void = {}) {
        let state = TeardownState()
        queue.async {
            work()
            DispatchQueue.main.async {
                state.isFinished = true
                completion()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [onTimeout, timeout] in
            if !state.isFinished { onTimeout(timeout) }
        }
    }
}

/// Only touched on the main thread.
private final class TeardownState {
    var isFinished = false
}
