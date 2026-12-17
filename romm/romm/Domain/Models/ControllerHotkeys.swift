import Foundation

/// A transient, one-off confirmation after a Select-held hotkey fires. The
/// player sees it for a moment over the game, same idea as a toast.
enum ControllerHotkeyFeedback: Equatable {
    case saved
    case loaded
    case fastForwardStarted
}

/// What the Select-held hotkeys do, answered by whatever owns the running
/// game. Kept abstract so `LibretroControllerInput` only has to know about
/// button combinations, never about save slots or the frontend's playback
/// speed.
protocol PControllerHotkeyActions: AnyObject {
    func quickSave()
    func quickLoad()
    func setFastForwarding(_ active: Bool)
}
