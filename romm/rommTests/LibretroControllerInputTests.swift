//
//  LibretroControllerInputTests.swift
//  rommTests
//
//  The menu shortcut chord: which libretro buttons must be held together for
//  each configured `EmulatorMenuShortcut`. tvOS relies on `.l1r1` resolving to
//  the shoulder buttons so L1+R1 opens the pause menu instead of B, which
//  doubles as the system Menu press there (see `LibretroGameViewController`).
//

import Testing
@testable import romm

@MainActor
struct LibretroControllerInputTests {
    @Test func noneShortcutHasNoChord() {
        #expect(LibretroControllerInput.comboButtons(for: .none).isEmpty)
    }

    @Test func l1r1ShortcutMapsToBothShoulderButtons() {
        #expect(LibretroControllerInput.comboButtons(for: .l1r1) == [.l, .r])
    }

    @Test func l3r3ShortcutMapsToBothThumbstickClicks() {
        #expect(LibretroControllerInput.comboButtons(for: .l3r3) == [.l3, .r3])
    }

    /// Confirm follows the profile's preferred physical position, independent
    /// of whatever `faceButtonsSwapped` the bindings used to get the pad's
    /// buttons onto these libretro values in the first place: a forced
    /// profile can legitimately disagree with the detected pad (see
    /// `ControllerProfileTests` for that mismatch at the preference level).
    @Test(arguments: [
        (LibretroABI.JoypadButton.a, true, EmulatorMenuCommand?.some(.confirm)),
        (.b, true, .back),
        (.b, false, .confirm),
        (.a, false, .back),
        (.x, true, nil),
        (.y, false, nil),
    ])
    func confirmFollowsTheProfilesPreferredPosition(
        button: LibretroABI.JoypadButton,
        confirmOnTheRight: Bool,
        expected: EmulatorMenuCommand?
    ) {
        #expect(LibretroControllerInput.menuCommand(for: button, confirmOnTheRight: confirmOnTheRight) == expected)
    }

    @Test func startStepsBackInTheMenu() {
        #expect(LibretroControllerInput.menuCommand(for: .start, confirmOnTheRight: false) == .back)
        #expect(LibretroControllerInput.menuCommand(for: .start, confirmOnTheRight: true) == .back)
    }

    /// End-to-end reproduction of the reported bug: PlayStation profile
    /// forced on a physically-connected Switch Pro controller. Before the
    /// fix, `swapsFaceButtons(detected:)` answered the profile instead of the
    /// pad, which `menuCommand` then (by construction) always resolved back
    /// to whichever libretro button `pad.buttonA` happens to drive, making
    /// the chosen profile's preferred position irrelevant.
    @Test func playStationProfileForcedOnANintendoPadStillConfirmsAtTheBottom() {
        let preference = FaceButtonSwapStub(profile: .playStation, isSwapped: false)
        let hardwareSwapped = preference.swapsFaceButtons(detected: .nintendo)
        let confirmOnTheRight = preference.confirmsOnTheRight(detected: .nintendo)
        #expect(!confirmOnTheRight) // PlayStation: bottom should confirm.

        // Physical bottom on a Nintendo pad is `pad.buttonB` (labelled "B"),
        // bound here exactly as `bindings(of:faceButtonsSwapped:)` would.
        let physicalBottom = LibretroControllerInput.faceButton(.right, swapped: hardwareSwapped)
        let physicalRight = LibretroControllerInput.faceButton(.bottom, swapped: hardwareSwapped)

        #expect(LibretroControllerInput.menuCommand(for: physicalBottom, confirmOnTheRight: confirmOnTheRight) == .confirm)
        #expect(LibretroControllerInput.menuCommand(for: physicalRight, confirmOnTheRight: confirmOnTheRight) == .back)
    }
}

private final class FaceButtonSwapStub: PControllerProfilePreference {
    var profile: ControllerProfile
    var isSwapped: Bool
    init(profile: ControllerProfile, isSwapped: Bool) {
        self.profile = profile
        self.isSwapped = isSwapped
    }
}
