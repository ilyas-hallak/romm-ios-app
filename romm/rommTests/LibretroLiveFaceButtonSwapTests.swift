import GameController
import Testing
@testable import romm

/// #408: the A/B swap toggled in the quick menu has to reach the core while
/// the game keeps running, the same way the TV player drives the input bridge.
@MainActor
@Suite(.serialized)
struct LibretroLiveFaceButtonSwapTests {

    private let frontend = LibretroFrontend.shared
    private let player = 1

    private func isPressed(_ button: LibretroABI.JoypadButton) -> Bool {
        frontend.isButtonPressed(Int(button.rawValue), player: player)
    }

    /// Press and release the pad's bottom button and report which core
    /// button it drove.
    private func coreButtonForBottomPress(_ pad: GCExtendedGamepad, input: LibretroControllerInput) -> LibretroABI.JoypadButton? {
        pad.buttonA.setValue(1)
        input.pollPad()
        let pressed = [LibretroABI.JoypadButton.a, .b, .x, .y].first(where: isPressed)
        pad.buttonA.setValue(0)
        input.pollPad()
        return pressed
    }

    @Test func swapConfirmedInTheMenuAppliesWithoutARestart() throws {
        let controller = GCController.withExtendedGamepad()
        let pad = try #require(controller.extendedGamepad)
        let preference = InMemoryControllerProfilePreference()
        let input = LibretroControllerInput(frontend: frontend, player: player, faceButtonSwap: preference)
        frontend.clearAllButtons(player: player)
        defer { frontend.clearAllButtons(player: player) }
        input.attach(to: controller)
        #expect(coreButtonForBottomPress(pad, input: input) == .b)

        // The quick menu toggles on the confirm press, from inside the pad's
        // own button handler, exactly like `TVPauseMenuView.toggleSwapFaceButtons`.
        input.onMenuCommand = { command in
            guard command == .confirm else { return }
            preference.isSwapped.toggle()
            input.reloadPreferences(for: controller)
        }
        input.isNavigatingMenu = true
        // A snapshot pad does not fire its handlers on `setValue`, so deliver
        // the events the way GameController would.
        pad.buttonA.setValue(1)
        pad.buttonA.valueChangedHandler?(pad.buttonA, 1, true)
        pad.buttonA.setValue(0)
        pad.buttonA.valueChangedHandler?(pad.buttonA, 0, false)
        #expect(preference.isSwapped)

        input.isNavigatingMenu = false
        input.reloadPreferences(for: controller)
        #expect(coreButtonForBottomPress(pad, input: input) == .a)
        #expect(!isPressed(.b))
    }
}

private final class InMemoryControllerProfilePreference: PControllerProfilePreference {
    var profile = ControllerProfile.automatic
    var isSwapped = false
}
