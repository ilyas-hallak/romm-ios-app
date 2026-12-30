import GameController

extension GCExtendedGamepad {
    /// `nil` on every pad but DualShock 4 and DualSense.
    nonisolated var touchpadClick: GCControllerButtonInput? {
        (self as? GCDualSenseGamepad)?.touchpadButton ?? (self as? GCDualShockGamepad)?.touchpadButton
    }

    nonisolated func selectElement(for choice: SelectButton) -> GCControllerButtonInput? {
        choice == .touchpad ? touchpadClick ?? buttonOptions : buttonOptions
    }

    /// Stops a press on Share or Create from recording the screen during a
    /// game, also while the touchpad is Select and the button does nothing.
    nonisolated func disableRecordingButton() {
        buttonOptions?.preferredSystemGestureState = .disabled
    }

    nonisolated func enableRecordingButton() {
        buttonOptions?.preferredSystemGestureState = .enabled
    }
}
