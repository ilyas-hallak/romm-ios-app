import Foundation

/// Decides what a held Select does, from L1/R1/R2 presses arriving while it is
/// down. Pure and synchronous: `LibretroControllerInput` is the only caller,
/// and it drives the ambiguity window itself (see `comboWindowElapsed`), so
/// this type never touches a clock or a timer and stays trivially testable.
///
/// Select is never forwarded to the core the instant it is pressed, because
/// that would mean a save/load/fast-forward combo always also sends a stray
/// Select press into the game. Instead it waits: if a claimed button (L1, R1,
/// R2) arrives before the window elapses, Select becomes a modifier for the
/// rest of this hold and never reaches the core by itself. If nothing claims
/// it in time, it is sent through as an ordinary press, so games that read
/// Select on their own (a PS1 title's map screen, say) still get it, just a
/// few milliseconds later.
struct ControllerHotkeyEngine {
    enum HotkeyButton {
        case r1, l1, r2, l2
    }

    enum Action: Equatable {
        case quickSave
        case quickLoad
        case setFastForwarding(Bool)
        case setRewinding(Bool)
    }

    /// What a Select release should do to the core.
    enum CoreReleaseOutcome {
        /// Nothing was pending, there is nothing to release.
        case nothing
        /// Select was released before the window elapsed and before any combo
        /// claimed it: send a full press-and-release so a quick tap still
        /// reaches the core.
        case tap
        /// The window had already elapsed and Select was forwarded as a real
        /// press: release it the same way.
        case release
    }

    /// How long a Select press waits for a second button before it is treated
    /// as plain input. Long enough to comfortably land a two-button press,
    /// short enough that holding Select on its own barely feels delayed.
    static let comboWindow: Duration = .milliseconds(180)

    private enum SelectState: Equatable {
        case idle
        case pending
        case forwardedToCore
        case modifier
    }

    private var state: SelectState = .idle
    private var claimedButtons: Set<HotkeyButton> = []
    private var fastForwardActive = false
    private var rewindActive = false

    /// - Returns: whether the caller should schedule a `comboWindow` timeout.
    mutating func selectPressed() -> Bool {
        guard state == .idle else { return false }
        state = .pending
        return true
    }

    /// Called once `comboWindow` has passed since `selectPressed()`. A no-op
    /// if a combo already resolved things, or Select was released, before the
    /// timer ran.
    /// - Returns: whether Select should now be forwarded to the core as a press.
    mutating func comboWindowElapsed() -> Bool {
        guard state == .pending else { return false }
        state = .forwardedToCore
        return true
    }

    /// - Returns: what the core should see for Select itself, plus any hold
    ///   actions still running that must be turned off now that Select let
    ///   go, however many of them there are (R2 and L2 can both be held at
    ///   once).
    mutating func selectReleased() -> (core: CoreReleaseOutcome, cleanup: [Action]) {
        defer {
            state = .idle
            claimedButtons.removeAll()
            fastForwardActive = false
            rewindActive = false
        }
        var cleanup: [Action] = []
        if fastForwardActive { cleanup.append(.setFastForwarding(false)) }
        if rewindActive { cleanup.append(.setRewinding(false)) }
        switch state {
        case .idle: return (.nothing, cleanup)
        case .pending: return (.tap, cleanup)
        case .forwardedToCore: return (.release, cleanup)
        case .modifier: return (.nothing, cleanup)
        }
    }

    /// - Returns: the action to perform, or `nil` when Select isn't acting as
    ///   a modifier right now, meaning the caller should forward the button
    ///   to the core as usual.
    mutating func buttonPressed(_ button: HotkeyButton) -> Action? {
        guard state == .pending || state == .modifier else { return nil }
        state = .modifier
        claimedButtons.insert(button)
        switch button {
        case .r1: return .quickSave
        case .l1: return .quickLoad
        case .r2:
            fastForwardActive = true
            return .setFastForwarding(true)
        case .l2:
            rewindActive = true
            return .setRewinding(true)
        }
    }

    /// - Returns: whether the release was claimed (and must not reach the
    ///   core either, since its press never did), plus the action to perform
    ///   for it, if any.
    mutating func buttonReleased(_ button: HotkeyButton) -> (consumed: Bool, action: Action?) {
        guard claimedButtons.remove(button) != nil else { return (false, nil) }
        if button == .r2, fastForwardActive {
            fastForwardActive = false
            return (true, .setFastForwarding(false))
        }
        if button == .l2, rewindActive {
            rewindActive = false
            return (true, .setRewinding(false))
        }
        return (true, nil)
    }
}
