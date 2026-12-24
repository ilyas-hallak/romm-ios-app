/// Keeps calls into the core out of a running frame.
///
/// The input poll runs inside `retro_run`, and a hotkey seen there would
/// otherwise save or load a state while the core is halfway through a frame.
@MainActor
final class LibretroFrameGate {
    private var isRunningFrame = false
    private var pendingActions: [() -> Void] = []

    func runFrame(_ frame: () -> Void) {
        isRunningFrame = true
        frame()
        isRunningFrame = false

        let actions = pendingActions
        pendingActions = []
        actions.forEach { $0() }
    }

    /// Runs right away between frames, otherwise once the current one is done.
    func performBetweenFrames(_ action: @escaping () -> Void) {
        if isRunningFrame {
            pendingActions.append(action)
        } else {
            action()
        }
    }
}
