import GameController
import os

/// Bridges one connected GCController to one libretro player.
///
/// Maps buttons, D-Pad and both thumbsticks. A core that never asks for the
/// sticks simply does not read them. While the in-game menu is open nothing
/// reaches the core, and the left stick steps through the menu instead.
///
/// Layout follows the SNES/libretro convention where the bottom face button
/// is RETRO_DEVICE_ID_JOYPAD_B (index 0) and the right face button is
/// RETRO_DEVICE_ID_JOYPAD_A (index 8), so physical A/B and X/Y are
/// cross-mapped from the Xbox-style GCController naming to the SNES layout.
/// `PGamepadFaceButtonSwap` flips those two pairs back for pads whose labels
/// run the other way round, decided per pad.
///
/// Writes go straight to the frontend's button state from the handler, exactly
/// like the touch path in LibretroTouchControllerView. The core reads that array from the
/// emulation thread; that is a pre-existing, deliberate arrangement here and
/// this class does not add synchronisation of its own.
@MainActor
final class LibretroControllerInput {

    private weak var frontend: LibretroFrontend?
    /// Libretro port this pad drives.
    private let player: Int
    private let menuShortcutPreference: PEmulatorMenuShortcutPreference?
    private let faceButtonSwap: PGamepadFaceButtonSwap?
    private let speedHotkeysPreference: PSpeedHotkeysPreference?
    private let selectButtonPreference: PSelectButtonPreference?
    var onMenuRequested: (() -> Void)?

    /// Fired for every menu step while `isNavigatingMenu` is on.
    var onMenuCommand: ((EmulatorMenuCommand) -> Void)?

    /// Set after construction, same as `onMenuRequested` above, because it
    /// also needs `self` from the owning session. `nil` on every platform and
    /// call site that doesn't opt in, which leaves Select exactly as before:
    /// a plain button straight to the core.
    var hotkeys: PControllerHotkeyActions?
    private var hotkeyEngine = ControllerHotkeyEngine()
    /// Cancelled on detach, a preference reload or the in-game menu opening,
    /// so a stale timeout can never fire into a hold that moved on in the
    /// meantime. Left running across an ordinary Select release: the engine's
    /// tolerance depends on this timer still firing later, see
    /// `ControllerHotkeyEngine`.
    private var selectHotkeyTimeoutTask: Task<Void, Never>?
    /// One claim-window timeout per hotkey button pressed while Select was
    /// idle, keyed the same way. Cancelled on detach, a preference reload or
    /// the in-game menu opening, left running otherwise for the same reason
    /// as `selectHotkeyTimeoutTask`.
    private var buttonClaimTimeoutTasks: [ControllerHotkeyEngine.HotkeyButton: Task<Void, Never>] = [:]

    /// While on, the pad steers the in-game menu and nothing reaches the core,
    /// which would otherwise still read the buttons while paused. Turning it on
    /// lifts whatever was held, so no button is left stuck down in the core.
    var isNavigatingMenu = false {
        didSet {
            guard isNavigatingMenu != oldValue else { return }
            stickX.reset()
            stickY.reset()
            if isNavigatingMenu {
                frontend?.clearAllButtons(player: player)
                // `send` skips the hotkey engine entirely while navigating the
                // menu, so a Select-held combo in flight when the menu opens
                // (reached via the Menu button, independent of this pad's own
                // bindings) would otherwise never see its matching release and
                // could leave fast forward stuck on, or a stale claim still
                // armed, after the menu closes.
                resetHotkeyState()
            }
        }
    }

    private var stickX = EmulatorMenuStickAxis(negative: .left, positive: .right)
    private var stickY = EmulatorMenuStickAxis(negative: .down, positive: .up)

    /// Digital buttons currently held, used to detect the menu shortcut combo.
    private var pressedButtons: Set<LibretroABI.JoypadButton> = []
    /// Guards the combo so it fires once per press instead of on every event
    /// while the buttons stay held.
    private var comboLatched = false

    /// The attached pad, sampled by `pollPad`.
    private weak var pad: GCExtendedGamepad?

    private struct ButtonBinding {
        let element: GCControllerButtonInput
        let button: LibretroABI.JoypadButton
    }

    /// Resolved once per attach or preference change, `pollPad` walks it every frame.
    private var buttonBindings: [ButtonBinding] = []

    /// Last stick positions handed on, so polling only forwards real movement.
    private var stickPositions: [LibretroABI.AnalogStick: SIMD2<Float>] = [:]

    /// The configured combo, resolved here instead of on every button event: the
    /// preference sits in UserDefaults and changes at most a handful of times per
    /// session, while `send` runs up to once a frame. Kept current by
    /// `reloadPreferences(for:)`.
    private var comboButtons: Set<LibretroABI.JoypadButton>

    /// Resolved for the attached pad, along with its button handlers.
    private var speedHotkeys = SpeedHotkeys.selectTriggers

    /// Whether the face buttons are swapped right now, purely a hardware fact
    /// used for the bindings into the core.
    private var faceButtonsSwapped = false

    /// Whether the in-game menu should confirm on the physically-right face
    /// button, the profile's preference, resolved once per attach alongside
    /// `faceButtonsSwapped` but independently of it (see `PGamepadFaceButtonSwap`).
    private var menuConfirmsOnTheRight = false

    /// Read on the device with
    /// `log stream --level info --predicate 'category == "PadInput"'`.
    private static let log = os.Logger(subsystem: Bundle.main.bundleIdentifier ?? "romm", category: "PadInput")

    init(
        frontend: LibretroFrontend,
        player: Int = 0,
        menuShortcutPreference: PEmulatorMenuShortcutPreference? = nil,
        faceButtonSwap: PGamepadFaceButtonSwap? = nil,
        speedHotkeysPreference: PSpeedHotkeysPreference? = nil,
        selectButtonPreference: PSelectButtonPreference? = nil
    ) {
        self.frontend = frontend
        self.player = player
        self.menuShortcutPreference = menuShortcutPreference
        self.faceButtonSwap = faceButtonSwap
        self.speedHotkeysPreference = speedHotkeysPreference
        self.selectButtonPreference = selectButtonPreference
        self.comboButtons = Self.comboButtons(for: menuShortcutPreference?.current ?? .none)
    }

    // MARK: - Connect / Disconnect

    /// Installs value-changed handlers on the given controller's extended gamepad.
    /// Safe to call with nil (no-op) so callers don't need an extra guard.
    func attach(to controller: GCController?) {
        guard let controller, let pad = controller.extendedGamepad else { return }

        // Pin handler delivery to the main queue. This is GameController's
        // default, but making it explicit is what lets the handlers below write
        // buttonState synchronously without an actor hop.
        controller.handlerQueue = .main

        self.pad = pad
        installButtonHandlers(on: pad)
        // Taken as the starting point, so the first poll does not centre a
        // stick that something else is holding for this player.
        stickPositions = [.left: Self.position(of: pad.leftThumbstick), .right: Self.position(of: pad.rightThumbstick)]
        pad.leftThumbstick.valueChangedHandler = stickHandler(for: .left)
        pad.rightThumbstick.valueChangedHandler = stickHandler(for: .right)
    }

    /// Picks up the face-button swap, the menu shortcut, the Select button and
    /// the speed hotkeys after they changed in the in-game menu, without
    /// restarting the core. Rebinding the handlers is what makes the swap live:
    /// the alternative, resolving the preference inside every handler, would pay
    /// a UserDefaults read per button event for a value that hardly ever changes.
    func reloadPreferences(for controller: GCController?) {
        comboButtons = Self.comboButtons(for: menuShortcutPreference?.current ?? .none)
        // A face button held while the swap lands would send its release to the
        // newly mapped button and leave the old one stuck down in the core.
        releaseFaceButtons()
        resetHotkeyState()
        guard let pad = controller?.extendedGamepad else {
            Self.log.info("player \(self.player + 1): preference reload found no pad, bindings unchanged")
            return
        }
        self.pad = pad
        installButtonHandlers(on: pad)
    }

    /// Brings the core up to date with the pad as it is right now. Runs from the
    /// core's input poll inside `retro_run`, so a press the system has already
    /// seen counts for this frame even if its handler has not run yet on the
    /// main queue. Only changes are forwarded, so whatever else drives this
    /// player is left alone. The menu combo is left to the handlers, opening
    /// the menu from inside `retro_run` would pause the core mid frame.
    func pollPad() {
        guard !isNavigatingMenu, let pad else { return }
        for binding in buttonBindings where binding.element.isPressed != pressedButtons.contains(binding.button) {
            // Routed through `send`, the same place the value-changed handlers
            // go, so a poll that catches a change first still applies the
            // hotkey engine instead of handing Select/L1/R1/R2 straight to the
            // core.
            send(binding.button, pressed: binding.element.isPressed)
        }
        pollStick(.left, pad.leftThumbstick)
        pollStick(.right, pad.rightThumbstick)
    }

    /// Removes all handlers from the controller and clears any latched buttons.
    func detach(from controller: GCController?) {
        clearHandlers(on: controller?.extendedGamepad)
        pad = nil
        buttonBindings = []
        stickPositions = [:]
        pressedButtons.removeAll()
        comboLatched = false
        stickX.reset()
        stickY.reset()
        resetHotkeyState()
        frontend?.clearAllButtons(player: player)
    }

    /// Drops whatever Select was in the middle of doing and turns off fast
    /// forward or rewind if either hold combo was active, so a detach or a
    /// preference reload never leaves the game stuck at speed or mid-rewind.
    /// Also releases Select itself in the core if the window had already
    /// elapsed with no combo, which `hotkeyEngine.forceReset()` alone can't do.
    private func resetHotkeyState() {
        selectHotkeyTimeoutTask?.cancel()
        selectHotkeyTimeoutTask = nil
        for task in buttonClaimTimeoutTasks.values { task.cancel() }
        buttonClaimTimeoutTasks.removeAll()
        let result = hotkeyEngine.forceReset()
        if result.releaseSelect {
            frontend?.setButton(.select, pressed: false, player: player)
        }
        guard let hotkeys else { return }
        for action in result.cleanup {
            perform(action, with: hotkeys)
        }
    }

    /// The menu step behind a libretro button, or `nil` when it does nothing in
    /// the menu. Confirm sits on whichever physical position the controller
    /// profile prefers: `confirmOnTheRight` already answers that against the
    /// detected pad, so the retro button for it is fixed (`.a` on the right,
    /// `.b` at the bottom), the same mapping every bound pad produces for that
    /// position regardless of its own swap (see `bindings(of:faceButtonsSwapped:)`).
    nonisolated static func menuCommand(
        for button: LibretroABI.JoypadButton,
        confirmOnTheRight: Bool
    ) -> EmulatorMenuCommand? {
        switch button {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .a, .b: return button == (confirmOnTheRight ? .a : .b) ? .confirm : .back
        case .start: return .back
        default: return nil
        }
    }

    // MARK: - Face button layout

    /// Where a face button sits on the pad, independent of what is printed on it.
    enum FaceButtonPosition: CaseIterable {
        case bottom, right, left, top
    }

    /// The libretro button a physical face button drives. `swapped` exchanges
    /// the two pairs for pads whose labels run the other way round.
    nonisolated static func faceButton(_ position: FaceButtonPosition, swapped: Bool) -> LibretroABI.JoypadButton {
        switch position {
        case .bottom: return swapped ? .a : .b
        case .right:  return swapped ? .b : .a
        case .left:   return swapped ? .x : .y
        case .top:    return swapped ? .y : .x
        }
    }

    // MARK: - Private helpers

    /// Every digital button of the pad and the libretro button it drives.
    private static func bindings(
        of pad: GCExtendedGamepad,
        faceButtonsSwapped swapped: Bool,
        selectButton: SelectButton
    ) -> [ButtonBinding] {
        var bindings: [ButtonBinding] = [
            .init(element: pad.dpad.up, button: .up),
            .init(element: pad.dpad.down, button: .down),
            .init(element: pad.dpad.left, button: .left),
            .init(element: pad.dpad.right, button: .right),
            // Face buttons (SNES/libretro layout: bottom = B, right = A, left = Y,
            // top = X). GCController uses Xbox names: buttonA = bottom, buttonB =
            // right, buttonX = left, buttonY = top. The pairs flip when the player
            // has told us their pad is labelled the other way round.
            .init(element: pad.buttonA, button: faceButton(.bottom, swapped: swapped)),
            .init(element: pad.buttonB, button: faceButton(.right, swapped: swapped)),
            .init(element: pad.buttonX, button: faceButton(.left, swapped: swapped)),
            .init(element: pad.buttonY, button: faceButton(.top, swapped: swapped)),
            .init(element: pad.leftShoulder, button: .l),
            .init(element: pad.rightShoulder, button: .r),
            // Triggers, treated as digital buttons, analog value ignored.
            .init(element: pad.leftTrigger, button: .l2),
            .init(element: pad.rightTrigger, button: .r2),
            // buttonMenu is always present on an extended gamepad and carries
            // Start, which most PS1 titles need to get past their title screen.
            // The in-game menu is reached via the on-screen menu button that
            // appears whenever the touch controls hide, or via the optional
            // shortcut combo.
            .init(element: pad.buttonMenu, button: .start)
        ]
        // Absent on some pads: thumbstick clicks, and Select, which those pads
        // simply do not have.
        if let l3 = pad.leftThumbstickButton { bindings.append(.init(element: l3, button: .l3)) }
        if let r3 = pad.rightThumbstickButton { bindings.append(.init(element: r3, button: .r3)) }
        if let select = pad.selectElement(for: selectButton) { bindings.append(.init(element: select, button: .select)) }
        return bindings
    }

    /// Without a preference, so everywhere but on tvOS, the pad's own button.
    private func selectButton(on pad: GCExtendedGamepad) -> SelectButton {
        guard let selectButtonPreference else { return .standard }
        return .resolved(chosen: selectButtonPreference.chosen, hasTouchpad: pad.touchpadClick != nil)
    }

    private func installButtonHandlers(on pad: GCExtendedGamepad) {
        let controller = pad.controller
        let detected = controller.flatMap(ControllerLayout.detect)
        faceButtonsSwapped = faceButtonSwap?.swapsFaceButtons(detected: detected) ?? false
        // Independent of the hardware swap above: the profile can legitimately
        // be forced against a different pad than what's actually connected.
        menuConfirmsOnTheRight = faceButtonSwap?.confirmsOnTheRight(detected: detected) ?? false
        // Select may have moved to the other one, only one of them may drive it.
        pad.buttonOptions?.valueChangedHandler = nil
        pad.touchpadClick?.valueChangedHandler = nil
        #if os(tvOS)
        pad.disableRecordingButton()
        #endif
        buttonBindings = Self.bindings(of: pad, faceButtonsSwapped: faceButtonsSwapped, selectButton: selectButton(on: pad))
        speedHotkeys = (speedHotkeysPreference?.current ?? .selectTriggers).supported(hasStickClicks: pad.hasStickClicks)
        Self.log.info("""
            player \(self.player + 1): \(controller?.vendorName ?? "unknown", privacy: .public) \
            [\(controller?.productCategory ?? "?", privacy: .public), \(String(describing: type(of: pad)), privacy: .public)], \
            detected: \(detected.map { String(describing: $0) } ?? "none", privacy: .public), \
            swapped: \(self.faceButtonsSwapped), confirmOnTheRight: \(self.menuConfirmsOnTheRight)
            """)
        for binding in buttonBindings {
            binding.element.valueChangedHandler = handler(for: binding.button)
        }
    }

    private static func position(of element: GCControllerDirectionPad) -> SIMD2<Float> {
        SIMD2(element.xAxis.value, element.yAxis.value)
    }

    private func pollStick(_ stick: LibretroABI.AnalogStick, _ element: GCControllerDirectionPad) {
        let position = Self.position(of: element)
        guard stickPositions[stick] != position else { return }
        stickPositions[stick] = position
        moveStick(stick, x: position.x, y: position.y)
    }

    /// Lifts all four face buttons in the core, whichever way round they are
    /// currently mapped.
    private func releaseFaceButtons() {
        for button in [LibretroABI.JoypadButton.a, .b, .x, .y] {
            send(button, pressed: false)
        }
    }

    /// Builds a handler that forwards one physical button to one libretro button.
    /// `handlerQueue` is pinned to `.main` in `attach`, so the assumeIsolated is
    /// sound and keeps the write on the same runloop turn as the input event.
    private func handler(for button: LibretroABI.JoypadButton) -> GCControllerButtonValueChangedHandler {
        return { [weak self] _, _, pressed in
            MainActor.assumeIsolated {
                self?.send(button, pressed: pressed)
            }
        }
    }

    /// GameController reports up as positive y, libretro wants it negative; x passes through.
    nonisolated static func libretroStickValue(x: Float, y: Float) -> (x: Double, y: Double) {
        (Double(x), Double(-y))
    }

    private func stickHandler(for stick: LibretroABI.AnalogStick) -> GCControllerDirectionPadValueChangedHandler {
        return { [weak self] _, x, y in
            MainActor.assumeIsolated {
                self?.moveStick(stick, x: x, y: y)
            }
        }
    }

    private func send(_ button: LibretroABI.JoypadButton, pressed: Bool) {
        if isNavigatingMenu {
            let command = Self.menuCommand(for: button, confirmOnTheRight: menuConfirmsOnTheRight)
            Self.log.info("""
                menu \(pressed ? "press" : "release", privacy: .public) \(String(describing: button), privacy: .public), \
                confirmOnTheRight: \(self.menuConfirmsOnTheRight), command: \(command.map { String(describing: $0) } ?? "none", privacy: .public)
                """)
            if pressed, let command {
                onMenuCommand?(command)
            }
        } else if !handleAsHotkey(button, pressed: pressed) {
            frontend?.setButton(button, pressed: pressed, player: player)
        }
        if pressed {
            pressedButtons.insert(button)
        } else {
            pressedButtons.remove(button)
        }
        updateMenuCombo()
    }

    /// Routes Select, the buttons its combos use (L1, R1, and R2, L2 unless the
    /// stick clicks took over) and the stick clicks when they are hotkeys
    /// through `hotkeyEngine`. Every other button, and the combo ones whenever
    /// Select isn't acting as a modifier, pass straight through untouched.
    /// - Returns: whether this press/release was handled here, so `send`
    ///   skips its own forward to the core.
    private func handleAsHotkey(_ button: LibretroABI.JoypadButton, pressed: Bool) -> Bool {
        guard let hotkeys else { return false }
        if button == .select {
            handleSelectHotkey(pressed: pressed, hotkeys: hotkeys)
            return true
        }
        if let thumbstick = Self.thumbstick(for: button, speedHotkeys: speedHotkeys) {
            return handleThumbstickHotkey(thumbstick, pressed: pressed, hotkeys: hotkeys)
        }
        guard let hotkeyButton = Self.hotkeyButton(for: button, speedHotkeys: speedHotkeys) else { return false }
        if pressed {
            if let action = hotkeyEngine.buttonPressed(hotkeyButton) {
                Self.log.info("select combo claimed \(String(describing: hotkeyButton), privacy: .public) -> \(String(describing: action), privacy: .public)")
                perform(action, with: hotkeys)
                return true
            }
            // Select isn't active yet: forward the press as ordinary input,
            // same as before, but keep a short claim window open in case
            // Select follows right behind it (see `ControllerHotkeyEngine`).
            if hotkeyEngine.buttonPressedWithoutSelect(hotkeyButton) {
                scheduleButtonClaimTimeout(hotkeyButton)
            }
            return false
        }
        let (consumed, action) = hotkeyEngine.buttonReleased(hotkeyButton)
        if let action {
            perform(action, with: hotkeys)
        }
        return consumed
    }

    /// - Returns: `false` when the click belongs to the game: a press while there
    ///   is nothing to rewind, and the release that goes with it.
    private func handleThumbstickHotkey(
        _ thumbstick: ControllerHotkeyEngine.Thumbstick,
        pressed: Bool,
        hotkeys: PControllerHotkeyActions
    ) -> Bool {
        guard pressed else {
            guard let action = hotkeyEngine.thumbstickReleased(thumbstick) else { return false }
            perform(action, with: hotkeys)
            return true
        }
        guard thumbstick == .right || hotkeys.canRewind else { return false }
        if let action = hotkeyEngine.thumbstickPressed(thumbstick) {
            perform(action, with: hotkeys)
        }
        return true
    }

    private func handleSelectHotkey(pressed: Bool, hotkeys: PControllerHotkeyActions) {
        if pressed {
            let result = hotkeyEngine.selectPressed()
            for claim in result.retroactiveClaims {
                Self.log.info("select combo claimed \(String(describing: claim.button), privacy: .public) in reverse order -> \(String(describing: claim.action), privacy: .public)")
                // The button already reached the core as ordinary input before
                // Select arrived to claim it: take that back, it must not also
                // act in the game (see `ControllerHotkeyEngine`).
                frontend?.setButton(Self.libretroButton(for: claim.button), pressed: false, player: player)
                perform(claim.action, with: hotkeys)
            }
            if result.scheduleComboTimeout {
                scheduleHotkeyComboWindowTimeout()
            }
            return
        }
        let outcome = hotkeyEngine.selectReleased()
        switch outcome.core {
        case .nothing:
            break
        case .tap:
            frontend?.setButton(.select, pressed: true, player: player)
            frontend?.setButton(.select, pressed: false, player: player)
        case .release:
            frontend?.setButton(.select, pressed: false, player: player)
        }
        for action in outcome.cleanup {
            perform(action, with: hotkeys)
        }
    }

    /// Fires once `ControllerHotkeyEngine.comboWindow` has passed since
    /// `selectPressed()`, resolving whatever it left pending: a press if
    /// Select is still down, or a press-and-release if it was already
    /// released early within the window. A no-op if a combo claimed Select
    /// first, since `comboWindowElapsed()` checks the engine is still waiting.
    private func scheduleHotkeyComboWindowTimeout() {
        selectHotkeyTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: ControllerHotkeyEngine.comboWindow)
            guard !Task.isCancelled, let self else { return }
            switch self.hotkeyEngine.comboWindowElapsed() {
            case .nothing:
                break
            case .forwardAsPress:
                self.frontend?.setButton(.select, pressed: true, player: self.player)
            case .forwardAsTap:
                self.frontend?.setButton(.select, pressed: true, player: self.player)
                self.frontend?.setButton(.select, pressed: false, player: self.player)
            }
        }
    }

    /// Fires once `ControllerHotkeyEngine.comboWindow` has passed since a
    /// hotkey-eligible button was pressed while Select was idle, closing its
    /// claim window: too late now for a trailing Select to reclaim it.
    private func scheduleButtonClaimTimeout(_ button: ControllerHotkeyEngine.HotkeyButton) {
        buttonClaimTimeoutTasks[button] = Task { [weak self] in
            try? await Task.sleep(for: ControllerHotkeyEngine.comboWindow)
            guard !Task.isCancelled, let self else { return }
            self.hotkeyEngine.buttonClaimWindowElapsed(button)
            self.buttonClaimTimeoutTasks[button] = nil
        }
    }

    private func perform(_ action: ControllerHotkeyEngine.Action, with hotkeys: PControllerHotkeyActions) {
        frontend?.frameGate.performBetweenFrames {
            switch action {
            case .quickSave: hotkeys.quickSave()
            case .quickLoad: hotkeys.quickLoad()
            case .setFastForwarding(let active): hotkeys.setFastForwarding(active)
            case .setRewinding(let active): hotkeys.setRewinding(active)
            }
        }
    }

    /// The libretro buttons Select can combine with.
    nonisolated static func hotkeyButton(
        for button: LibretroABI.JoypadButton,
        speedHotkeys: SpeedHotkeys
    ) -> ControllerHotkeyEngine.HotkeyButton? {
        switch button {
        case .r: return .r1
        case .l: return .l1
        case .r2 where speedHotkeys == .selectTriggers: return .r2
        case .l2 where speedHotkeys == .selectTriggers: return .l2
        default: return nil
        }
    }

    /// The stick click behind a button, or `nil` while those belong to the game.
    nonisolated static func thumbstick(
        for button: LibretroABI.JoypadButton,
        speedHotkeys: SpeedHotkeys
    ) -> ControllerHotkeyEngine.Thumbstick? {
        guard speedHotkeys == .thumbsticks else { return nil }
        switch button {
        case .l3: return .left
        case .r3: return .right
        default: return nil
        }
    }

    /// The inverse of `hotkeyButton(for:)`, used to take back a button's press
    /// from the core once a trailing Select reclaims it for a combo.
    private static func libretroButton(for button: ControllerHotkeyEngine.HotkeyButton) -> LibretroABI.JoypadButton {
        switch button {
        case .r1: return .r
        case .l1: return .l
        case .r2: return .r2
        case .l2: return .l2
        }
    }

    /// Fires once when every button of the configured combo is held. Outside the
    /// menu it opens it and the buttons keep going to the core as normal. Inside
    /// the menu it closes it, so the same shortcut works both ways.
    private func updateMenuCombo() {
        let combo = comboButtons
        guard !combo.isEmpty else {
            comboLatched = false
            return
        }
        guard combo.isSubset(of: pressedButtons) else {
            comboLatched = false
            return
        }
        guard !comboLatched else { return }
        comboLatched = true
        if isNavigatingMenu {
            onMenuCommand?(.back)
        } else {
            onMenuRequested?()
        }
    }

    private func moveStick(_ stick: LibretroABI.AnalogStick, x: Float, y: Float) {
        stickPositions[stick] = SIMD2(x, y)
        guard isNavigatingMenu else {
            let mapped = Self.libretroStickValue(x: x, y: y)
            frontend?.setStick(stick, x: mapped.x, y: mapped.y, player: player)
            return
        }
        guard stick == .left else { return }
        for command in [stickX.update(x), stickY.update(y)].compactMap({ $0 }) {
            onMenuCommand?(command)
        }
    }

    /// The libretro buttons that must be held together to trigger the menu
    /// shortcut combo, for the configured `EmulatorMenuShortcut`.
    nonisolated static func comboButtons(for shortcut: EmulatorMenuShortcut) -> Set<LibretroABI.JoypadButton> {
        switch shortcut {
        case .none: return []
        case .l3r3: return [.l3, .r3]
        case .l1r1: return [.l, .r]
        }
    }

    private func clearHandlers(on pad: GCExtendedGamepad?) {
        guard let pad else { return }
        pad.dpad.up.valueChangedHandler    = nil
        pad.dpad.down.valueChangedHandler  = nil
        pad.dpad.left.valueChangedHandler  = nil
        pad.dpad.right.valueChangedHandler = nil
        pad.buttonA.valueChangedHandler    = nil
        pad.buttonB.valueChangedHandler    = nil
        pad.buttonX.valueChangedHandler    = nil
        pad.buttonY.valueChangedHandler    = nil
        pad.leftShoulder.valueChangedHandler  = nil
        pad.rightShoulder.valueChangedHandler = nil
        pad.leftTrigger.valueChangedHandler   = nil
        pad.rightTrigger.valueChangedHandler  = nil
        pad.leftThumbstickButton?.valueChangedHandler  = nil
        pad.rightThumbstickButton?.valueChangedHandler = nil
        pad.buttonMenu.valueChangedHandler     = nil
        pad.buttonOptions?.valueChangedHandler = nil
        pad.touchpadClick?.valueChangedHandler = nil
        #if os(tvOS)
        pad.enableRecordingButton()
        #endif
        pad.leftThumbstick.valueChangedHandler  = nil
        pad.rightThumbstick.valueChangedHandler = nil
    }
}

extension ControllerLayout {
    /// The family of a connected pad. GameController's own profile classes
    /// settle PlayStation and Xbox pads, the names cover the rest, see
    /// `detect(productCategory:vendorName:)`.
    static func detect(_ controller: GCController) -> ControllerLayout? {
        switch controller.extendedGamepad {
        case is GCDualSenseGamepad, is GCDualShockGamepad: return .playStation
        case is GCXboxGamepad: return .xbox
        default: return detect(productCategory: controller.productCategory, vendorName: controller.vendorName)
        }
    }
}
