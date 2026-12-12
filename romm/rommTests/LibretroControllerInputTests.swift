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

    /// Confirm sits on the bottom button by default and on the right one once
    /// swapped, the press tvOS itself would always read as Back.
    @Test(arguments: [
        (LibretroControllerInput.FaceButtonPosition.bottom, false, EmulatorMenuCommand?.some(.confirm)),
        (.right, false, .back),
        (.bottom, true, .back),
        (.right, true, .confirm),
        (.left, false, nil),
        (.top, true, nil),
    ])
    func faceButtonDrivesTheMenuDependingOnTheSwap(
        position: LibretroControllerInput.FaceButtonPosition,
        swapped: Bool,
        expected: EmulatorMenuCommand?
    ) {
        let button = LibretroControllerInput.faceButton(position, swapped: swapped)
        #expect(LibretroControllerInput.menuCommand(for: button) == expected)
    }
}
