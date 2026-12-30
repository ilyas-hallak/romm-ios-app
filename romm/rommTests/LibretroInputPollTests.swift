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

    private func makeInput(
        with controller: GCController,
        speedHotkeysPreference: PSpeedHotkeysPreference? = nil
    ) -> LibretroControllerInput {
        frontend.clearAllButtons(player: player)
        let input = LibretroControllerInput(frontend: frontend, player: player, speedHotkeysPreference: speedHotkeysPreference)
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

    /// Saving a state halfway through `retro_run` is not safe for a core.
    @Test func aHotkeyPressedDuringAFrameWaitsForItsEnd() throws {
        let controller = GCController.withExtendedGamepad()
        let pad = try #require(controller.extendedGamepad)
        let select = try #require(pad.buttonOptions)
        let input = makeInput(with: controller)
        let hotkeys = HotkeySpy()
        input.hotkeys = hotkeys
        defer { input.detach(from: controller) }

        select.setValue(1)
        pad.rightShoulder.setValue(1)
        var savesDuringFrame = 0
        frontend.frameGate.runFrame {
            input.pollPad()
            input.pollPad()
            savesDuringFrame = hotkeys.quickSaveCount
        }

        #expect(savesDuringFrame == 0)
        #expect(hotkeys.quickSaveCount == 1)
    }

    @Test func theLeftStickClickRewindsInsteadOfReachingTheGame() throws {
        let hotkeys = HotkeySpy()
        hotkeys.canRewind = true
        let (input, controller) = try makeStickHotkeyInput(hotkeys: hotkeys)
        let click = try #require(controller.extendedGamepad?.leftThumbstickButton)
        defer { input.detach(from: controller) }

        click.setValue(1)
        input.pollPad()
        #expect(hotkeys.rewinding == [true])
        #expect(!isPressed(.l3))

        click.setValue(0)
        input.pollPad()
        #expect(hotkeys.rewinding == [true, false])
    }

    /// Some cores record nothing to rewind to, their games may need the click.
    @Test func theLeftStickClickReachesAGameThatCannotRewind() throws {
        let hotkeys = HotkeySpy()
        let (input, controller) = try makeStickHotkeyInput(hotkeys: hotkeys)
        let click = try #require(controller.extendedGamepad?.leftThumbstickButton)
        defer { input.detach(from: controller) }

        click.setValue(1)
        input.pollPad()
        #expect(isPressed(.l3))
        #expect(hotkeys.rewinding.isEmpty)

        click.setValue(0)
        input.pollPad()
        #expect(!isPressed(.l3))
    }

    @Test func theRightStickClickFastForwardsWithoutRewind() throws {
        let hotkeys = HotkeySpy()
        let (input, controller) = try makeStickHotkeyInput(hotkeys: hotkeys)
        let click = try #require(controller.extendedGamepad?.rightThumbstickButton)
        defer { input.detach(from: controller) }

        click.setValue(1)
        input.pollPad()
        #expect(hotkeys.fastForwarding == [true])
        #expect(!isPressed(.r3))
    }

    private func makeStickHotkeyInput(hotkeys: HotkeySpy) throws -> (LibretroControllerInput, GCController) {
        let controller = GCController.withExtendedGamepad()
        try #require(controller.extendedGamepad?.hasStickClicks == true)
        let input = makeInput(with: controller, speedHotkeysPreference: SpeedHotkeysStub(current: .thumbsticks))
        input.hotkeys = hotkeys
        return (input, controller)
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

@MainActor
private final class HotkeySpy: PControllerHotkeyActions {
    private(set) var quickSaveCount = 0
    private(set) var fastForwarding: [Bool] = []
    private(set) var rewinding: [Bool] = []
    var canRewind = false

    func quickSave() { quickSaveCount += 1 }
    func quickLoad() {}
    func setFastForwarding(_ active: Bool) { fastForwarding.append(active) }
    func setRewinding(_ active: Bool) { rewinding.append(active) }
}

private final class SpeedHotkeysStub: PSpeedHotkeysPreference {
    var current: SpeedHotkeys

    init(current: SpeedHotkeys) {
        self.current = current
    }
}
