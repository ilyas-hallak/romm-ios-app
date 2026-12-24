import GameController
import Testing
@testable import romm

/// `pollPad` runs from the core's input poll, so a press counts for the frame
/// being run even when its handler has not reached the main queue yet. The
/// handlers are removed here to stand in for exactly that.
@MainActor
struct LibretroInputPollTests {

    private let frontend = LibretroFrontend.shared
    private let player = 1

    private func makeInput(with controller: GCController) -> LibretroControllerInput {
        frontend.clearAllButtons(player: player)
        let input = LibretroControllerInput(frontend: frontend, player: player)
        input.attach(to: controller)
        if let pad = controller.extendedGamepad {
            for element in pad.allButtons { element.valueChangedHandler = nil }
            pad.leftThumbstick.valueChangedHandler = nil
            pad.rightThumbstick.valueChangedHandler = nil
        }
        return input
    }

    private func isPressed(_ button: LibretroABI.JoypadButton) -> Bool {
        frontend.isButtonPressed(Int(button.rawValue), player: player)
    }

    @Test func picksUpAPressTheHandlerHasNotDelivered() throws {
        let controller = GCController.withExtendedGamepad()
        let pad = try #require(controller.extendedGamepad)
        let input = makeInput(with: controller)
        defer { frontend.clearAllButtons(player: player) }

        pad.buttonA.setValue(1)
        #expect(!isPressed(.b))
        input.pollPad()
        #expect(isPressed(.b))

        pad.buttonA.setValue(0)
        input.pollPad()
        #expect(!isPressed(.b))
    }

    @Test func picksUpTheSticks() throws {
        let controller = GCController.withExtendedGamepad()
        let pad = try #require(controller.extendedGamepad)
        let input = makeInput(with: controller)
        defer { frontend.clearAllButtons(player: player) }

        pad.leftThumbstick.setValueForXAxis(1, yAxis: 1)
        input.pollPad()

        #expect(frontend.stickAxis(index: LibretroABI.AnalogStick.left.rawValue, axis: LibretroABI.ANALOG_AXIS_X, player: player) == 32767)
        #expect(frontend.stickAxis(index: LibretroABI.AnalogStick.left.rawValue, axis: LibretroABI.ANALOG_AXIS_Y, player: player) == -32767)
    }

    /// Only changes are forwarded. A button set by another source for the same
    /// player, such as the touch overlay, must survive a poll of an idle pad.
    @Test func leavesOtherSourcesAlone() {
        let input = makeInput(with: GCController.withExtendedGamepad())
        defer { frontend.clearAllButtons(player: player) }

        frontend.setButton(.x, pressed: true, player: player)
        frontend.setStick(.right, x: 1, y: 0, player: player)
        input.pollPad()

        #expect(isPressed(.x))
        #expect(frontend.stickAxis(index: LibretroABI.AnalogStick.right.rawValue, axis: LibretroABI.ANALOG_AXIS_X, player: player) == 32767)
    }

    /// The frontend is shared, so the speed must not reach the next game.
    @Test func fastForwardEndsWithTheGame() {
        frontend.setFastForwarding(true)
        defer { frontend.setFastForwarding(false) }

        frontend.stop()

        #expect(!frontend.isFastForwarding)
    }

    /// The menu reads the pad through its handlers, the core gets nothing.
    @Test func staysOutOfTheWayWhileTheMenuIsOpen() throws {
        let controller = GCController.withExtendedGamepad()
        let pad = try #require(controller.extendedGamepad)
        let input = makeInput(with: controller)
        defer { frontend.clearAllButtons(player: player) }

        input.isNavigatingMenu = true
        pad.buttonA.setValue(1)
        input.pollPad()

        #expect(!isPressed(.b))
    }
}
