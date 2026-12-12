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

    /// Confirm stays on the pad's `buttonA` and Back on `buttonB` whether or
    /// not the swap is on, matching what tvOS does with them. The swap only
    /// changes which libretro button carries them to the core.
    @Test(arguments: [
        (LibretroControllerInput.FaceButtonPosition.bottom, false, EmulatorMenuCommand?.some(.confirm)),
        (.right, false, .back),
        (.bottom, true, .confirm),
        (.right, true, .back),
        (.left, false, nil),
        (.top, true, nil),
    ])
    func confirmStaysOnThePadsAButtonWhateverTheSwap(
        position: LibretroControllerInput.FaceButtonPosition,
        swapped: Bool,
        expected: EmulatorMenuCommand?
    ) {
        let button = LibretroControllerInput.faceButton(position, swapped: swapped)
        #expect(LibretroControllerInput.menuCommand(for: button, faceButtonsSwapped: swapped) == expected)
    }

    @Test func startStepsBackInTheMenu() {
        #expect(LibretroControllerInput.menuCommand(for: .start, faceButtonsSwapped: false) == .back)
        #expect(LibretroControllerInput.menuCommand(for: .start, faceButtonsSwapped: true) == .back)
    }
}
