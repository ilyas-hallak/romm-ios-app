import Foundation

/// A transient, one-off confirmation after a Select-held hotkey fires. The
/// player sees it for a moment over the game, same idea as a toast. Rewind has
/// its own persistent overlay instead (`LibretroRewindController.onProgress`),
/// this only covers the combo firing with nothing captured yet to rewind to.
enum ControllerHotkeyFeedback: Equatable {
    case saved
    case loaded
    case fastForwardStarted
    case rewindUnavailable
}

/// What the Select-held hotkeys do, answered by whatever owns the running
/// game. Kept abstract so `LibretroControllerInput` only has to know about
/// button combinations, never about save slots, the frontend's playback
/// speed, or the rewind buffer.
protocol PControllerHotkeyActions: AnyObject {
    func quickSave()
    func quickLoad()
    func setFastForwarding(_ active: Bool)
    /// Whether this game records anything to rewind to. While it does not, a
    /// stick click meant for rewinding stays with the game.
    var canRewind: Bool { get }
    /// A no-op when rewind is off in settings or the core doesn't support it
    /// (`LibretroCore.supportsRewind`): the combo detector doesn't need to
    /// check either itself.
    func setRewinding(_ active: Bool)
}
