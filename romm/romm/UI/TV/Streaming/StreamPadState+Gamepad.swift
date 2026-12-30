import GameController

nonisolated extension StreamPadState {
    static let analogButton = 16

    /// - Parameter swapsFaceButtons: For pads whose A sits on the right, so a
    ///   button does the same as in a game that runs on the Apple TV.
    init(_ pad: GCExtendedGamepad, selectButton: SelectButton, swapsFaceButtons: Bool) {
        let digital: [(Int, GCControllerButtonInput?)] = [
            (0, swapsFaceButtons ? pad.buttonB : pad.buttonA), (1, swapsFaceButtons ? pad.buttonA : pad.buttonB),
            (2, swapsFaceButtons ? pad.buttonY : pad.buttonX), (3, swapsFaceButtons ? pad.buttonX : pad.buttonY),
            (4, pad.leftShoulder), (5, pad.rightShoulder),
            (8, pad.selectElement(for: selectButton)), (9, pad.buttonMenu),
            (10, pad.leftThumbstickButton), (11, pad.rightThumbstickButton),
            (12, pad.dpad.up), (13, pad.dpad.down), (14, pad.dpad.left), (15, pad.dpad.right),
        ]
        for (index, button) in digital { buttons[index] = button?.isPressed == true ? 1 : 0 }
        buttons[6] = pad.leftTrigger.value
        buttons[7] = pad.rightTrigger.value
        axes = [
            pad.leftThumbstick.xAxis.value, -pad.leftThumbstick.yAxis.value,
            pad.rightThumbstick.xAxis.value, -pad.rightThumbstick.yAxis.value,
        ]
    }

    /// L1 and R1 like in the built-in emulators. Select and Start too, for
    /// games that need both shoulder buttons.
    var isMenuShortcut: Bool {
        (buttons[4] > 0 && buttons[5] > 0) || (buttons[8] > 0 && buttons[9] > 0)
    }
}
