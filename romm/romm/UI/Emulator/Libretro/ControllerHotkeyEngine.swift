import Foundation

/// Decides what a held Select does, from L1/R1/R2/L2 presses arriving close to
/// it in time, in either order. Pure and synchronous: `LibretroControllerInput`
/// is the only caller, and it drives every timeout itself (see
/// `comboWindowElapsed` and `buttonClaimWindowElapsed`), so this type never
/// touches a clock or a timer and stays trivially testable.
///
/// Select is never forwarded to the core the instant it is pressed, because
/// that would mean a save/load/fast-forward/rewind combo always also sends a
/// stray Select press into the game. Instead it waits out `comboWindow`: a
/// claimed button (L1, R1, R2, L2) arriving before the window elapses turns
/// Select into a modifier for the rest of this hold, and it never reaches the
/// core by itself. If nothing claims it in time, it is sent through as
/// ordinary input, so games that read Select on their own (a PS1 title's map
/// screen, say) still get it, just a little later.
///
/// Real presses on a controller rarely land on the same frame, so the window
/// also tolerates Select coming second: a button pressed first is forwarded to
/// the core immediately, as always, but still opens its own `comboWindow` (see
/// `buttonPressedWithoutSelect`); a Select that follows inside it reclaims the
/// button, taking back its stray press to the core and firing the action
/// instead. The same tolerance covers Select being released a little early:
/// its own window keeps running past the release, so a button that follows
/// shortly after still completes the combo.
struct ControllerHotkeyEngine {
    enum HotkeyButton {
        case r1, l1, r2, l2
    }

    /// Stick clicks, each a hotkey of its own that needs no Select.
    enum Thumbstick {
        case left, right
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

    /// What `comboWindowElapsed()` asks the caller to forward to the core.
    enum SelectTimeoutOutcome: Equatable {
        /// A combo already claimed Select, or it was already resolved; nothing
        /// to do.
        case nothing
        /// Select was already released during the window: send a full
        /// press-and-release now.
        case forwardAsTap
        /// Select is still held: send a press now, a `.release` is owed once
        /// it actually lets go.
        case forwardAsPress
    }

    /// How long a button and Select can be apart, in either order, and still
    /// combine into a hotkey: long enough that two presses a human makes a
    /// beat apart (or a Select release that lands just ahead of the second
    /// button) still land the combo, short enough that an ordinary long hold
    /// of either button clearly stops looking like one half of a combo.
    static let comboWindow: Duration = .milliseconds(450)

    private enum SelectState: Equatable {
        case idle
        /// Waiting out `comboWindow`. `heldDown` is false once Select has
        /// already been released early; the window still runs its course so a
        /// trailing button press can complete the combo.
        case pending(heldDown: Bool)
        /// The window elapsed with Select still down and no combo claimed it:
        /// it is now ordinary input in the core, awaiting its `.release`.
        case forwardedToCore
        /// A combo claimed Select; it never reaches the core on its own.
        case modifier
    }

    private var state: SelectState = .idle
    private var claimedButtons: Set<HotkeyButton> = []
    /// Buttons pressed while Select was idle, each still inside its own
    /// `comboWindow`: a Select press arriving now reclaims them.
    private var openClaims: Set<HotkeyButton> = []
    private var fastForwardActive = false
    private var rewindActive = false
    private var heldThumbsticks: Set<Thumbstick> = []

    /// - Returns: whether the caller should schedule a `comboWindow` timeout
    ///   for Select itself. Always false when a button already opened a claim
    ///   (see `retroactiveClaims` on the result instead), or when Select is
    ///   already down.
    mutating func selectPressed() -> SelectPressOutcome {
        guard state == .idle else {
            return SelectPressOutcome(scheduleComboTimeout: false, retroactiveClaims: [])
        }
        guard openClaims.isEmpty else {
            let claims = openClaims.map { SelectPressOutcome.RetroactiveClaim(button: $0, action: claim($0)) }
            openClaims.removeAll()
            state = .modifier
            return SelectPressOutcome(scheduleComboTimeout: false, retroactiveClaims: claims)
        }
        state = .pending(heldDown: true)
        return SelectPressOutcome(scheduleComboTimeout: true, retroactiveClaims: [])
    }

    /// Called once `comboWindow` has passed since `selectPressed()`. A no-op
    /// if a combo already claimed Select before the timer ran.
    mutating func comboWindowElapsed() -> SelectTimeoutOutcome {
        switch state {
        case .pending(heldDown: true):
            state = .forwardedToCore
            return .forwardAsPress
        case .pending(heldDown: false):
            state = .idle
            return .forwardAsTap
        case .idle, .forwardedToCore, .modifier:
            return .nothing
        }
    }

    /// - Returns: what the core should see for Select itself, plus any hold
    ///   actions still running that must be turned off now that Select let
    ///   go, however many of them there are (R2 and L2 can both be held at
    ///   once).
    mutating func selectReleased() -> (core: CoreReleaseOutcome, cleanup: [Action]) {
        switch state {
        case .idle:
            return (.nothing, [])
        case .pending(heldDown: true):
            // Keep the window running: a button that follows within
            // `comboWindow` can still complete the combo, see the type doc.
            state = .pending(heldDown: false)
            return (.nothing, [])
        case .pending(heldDown: false):
            return (.nothing, [])
        case .forwardedToCore:
            state = .idle
            return (.release, [])
        case .modifier:
            let cleanup = activeHoldCleanup()
            state = .idle
            claimedButtons.removeAll()
            fastForwardActive = false
            rewindActive = false
            return (.nothing, cleanup)
        }
    }

    /// - Returns: the action to perform, or `nil` when Select isn't acting as
    ///   a modifier right now, meaning the caller should forward the button
    ///   to the core as usual.
    mutating func buttonPressed(_ button: HotkeyButton) -> Action? {
        switch state {
        case .pending, .modifier:
            state = .modifier
            return claim(button)
        case .idle, .forwardedToCore:
            return nil
        }
    }

    /// Called for a hotkey-eligible button pressed while Select isn't active
    /// (`buttonPressed(_:)` returned `nil`). The button still goes to the core
    /// immediately, as ordinary input; this only opens a window in which a
    /// Select press can reclaim it.
    /// - Returns: whether the caller should schedule a `comboWindow` timeout
    ///   for this button.
    mutating func buttonPressedWithoutSelect(_ button: HotkeyButton) -> Bool {
        guard state == .idle else { return false }
        openClaims.insert(button)
        return true
    }

    /// Closes a button's claim window, whether it was ever opened or not: a
    /// physical release ends its chance to be reclaimed by a trailing Select.
    mutating func buttonClaimWindowElapsed(_ button: HotkeyButton) {
        openClaims.remove(button)
    }

    /// - Returns: whether the release was claimed (and must not reach the
    ///   core either, since its press never did, or was already taken back),
    ///   plus the action to perform for it, if any.
    mutating func buttonReleased(_ button: HotkeyButton) -> (consumed: Bool, action: Action?) {
        guard claimedButtons.remove(button) != nil else {
            openClaims.remove(button)
            return (false, nil)
        }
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

    /// - Returns: `nil` when the stick already counts as held, a press can be
    ///   reported twice (by the handler and by the frame poll).
    mutating func thumbstickPressed(_ stick: Thumbstick) -> Action? {
        heldThumbsticks.insert(stick).inserted ? Self.action(for: stick, active: true) : nil
    }

    mutating func thumbstickReleased(_ stick: Thumbstick) -> Action? {
        heldThumbsticks.remove(stick).map { Self.action(for: $0, active: false) }
    }

    /// Drops any in-flight Select hold or button claim immediately, with no
    /// grace period: for when input is about to stop entirely (a detach, the
    /// in-game menu opening, a preference reload), never for an ordinary
    /// release.
    /// - Returns: whether Select itself must be released in the core (the
    ///   window had already elapsed with no combo), plus any hold actions to
    ///   turn off.
    mutating func forceReset() -> (releaseSelect: Bool, cleanup: [Action]) {
        openClaims.removeAll()
        let releaseSelect = state == .forwardedToCore
        let cleanup = activeHoldCleanup() + heldThumbsticks.map { Self.action(for: $0, active: false) }
        state = .idle
        claimedButtons.removeAll()
        heldThumbsticks.removeAll()
        fastForwardActive = false
        rewindActive = false
        return (releaseSelect, cleanup)
    }

    private func activeHoldCleanup() -> [Action] {
        var cleanup: [Action] = []
        if fastForwardActive { cleanup.append(.setFastForwarding(false)) }
        if rewindActive { cleanup.append(.setRewinding(false)) }
        return cleanup
    }

    private static func action(for stick: Thumbstick, active: Bool) -> Action {
        switch stick {
        case .left: .setRewinding(active)
        case .right: .setFastForwarding(active)
        }
    }

    private mutating func claim(_ button: HotkeyButton) -> Action {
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
}

/// What `selectPressed()` asks the caller to do.
struct SelectPressOutcome: Equatable {
    /// Whether the caller should schedule a `comboWindow` timeout for this
    /// Select hold.
    let scheduleComboTimeout: Bool
    /// Buttons that were already pressed, and sent straight to the core since
    /// nothing suggested a combo yet, within their own still-open
    /// `comboWindow`: each must be taken back from the core and replaced by
    /// its action.
    let retroactiveClaims: [RetroactiveClaim]

    struct RetroactiveClaim: Equatable {
        let button: ControllerHotkeyEngine.HotkeyButton
        let action: ControllerHotkeyEngine.Action
    }
}
