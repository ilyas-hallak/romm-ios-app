//
//  LibretroControllerInputTests.swift
//  rommTests
//
//  The menu shortcut chord: which libretro buttons must be held together for
//  each configured `EmulatorMenuShortcut`. tvOS relies on `.l1r1` resolving to
//  the shoulder buttons so L1+R1 opens the pause menu instead of B, which
//  doubles as the system Menu press there (see `LibretroGameViewController`).
//

import Foundation
import GameController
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

    /// Reproduces #408: toggling the swap while a game is running must change
    /// what a physical press drives immediately, not only on the next launch.
    /// `installButtonHandlers` rebuilds its bindings from `faceButtonSwap?.
    /// swapsFaceButtons(detected:)` on every call (`attach`, and again on
    /// `reloadPreferences`), so the same preference instance answering
    /// differently after `isSwapped` changes is exactly what makes a rebind
    /// live instead of frozen from session start.
    @Test func togglingThePreferenceMidSessionChangesTheGameplayBindingImmediately() {
        let preference = FaceButtonSwapStub(profile: .automatic, isSwapped: false)

        let beforeSwapped = preference.swapsFaceButtons(detected: .xbox)
        let physicalBottomBefore = LibretroControllerInput.faceButton(.bottom, swapped: beforeSwapped)
        #expect(physicalBottomBefore == .b)

        // The in-game toggle only ever does this: flip the same preference
        // instance, then rebuild bindings from it again. No new session, no
        // restart.
        preference.isSwapped = true

        let afterSwapped = preference.swapsFaceButtons(detected: .xbox)
        let physicalBottomAfter = LibretroControllerInput.faceButton(.bottom, swapped: afterSwapped)
        #expect(physicalBottomAfter == .a)
        #expect(physicalBottomAfter != physicalBottomBefore)
    }

    /// The same toggle must leave the menu's confirm position consistent with
    /// gameplay: whichever physical button now drives the core's `.a` is also
    /// the one the menu treats as confirm, both read fresh off the same
    /// preference after the flip.
    @Test func togglingThePreferenceMidSessionKeepsMenuConfirmInSyncWithGameplay() {
        let preference = FaceButtonSwapStub(profile: .automatic, isSwapped: false)
        preference.isSwapped = true

        let swapped = preference.swapsFaceButtons(detected: .xbox)
        let confirmOnTheRight = preference.confirmsOnTheRight(detected: .xbox)
        let physicalBottom = LibretroControllerInput.faceButton(.bottom, swapped: swapped)

        #expect(LibretroControllerInput.menuCommand(for: physicalBottom, confirmOnTheRight: confirmOnTheRight) == .confirm)
    }

    /// Select, L1, R1, L2 and R2 drive the hotkey engine, never a face button:
    /// the swap only ever exchanges the A/B and X/Y pairs (see `faceButton`),
    /// so it must never be able to turn one of these into a face button or
    /// vice versa, whatever the preference answers.
    @Test(arguments: [
        LibretroABI.JoypadButton.select, .l, .r, .l2, .r2,
    ])
    func hotkeyEligibleButtonsAreUnreachableFromTheFaceButtonSwap(button: LibretroABI.JoypadButton) {
        let faceButtons: Set<LibretroABI.JoypadButton> = [.a, .b, .x, .y]
        #expect(!faceButtons.contains(button))
        for swapped in [false, true] {
            for position in LibretroControllerInput.FaceButtonPosition.allCases {
                #expect(LibretroControllerInput.faceButton(position, swapped: swapped) != button)
            }
        }
    }

    @Test func stickClicksReachTheGameUnlessTheyAreHotkeys() {
        #expect(LibretroControllerInput.thumbstick(for: .l3, speedHotkeys: .selectTriggers) == nil)
        #expect(LibretroControllerInput.thumbstick(for: .r3, speedHotkeys: .selectTriggers) == nil)
        #expect(LibretroControllerInput.thumbstick(for: .l3, speedHotkeys: .thumbsticks) == .left)
        #expect(LibretroControllerInput.thumbstick(for: .r3, speedHotkeys: .thumbsticks) == .right)
    }

    @Test func onlyTheTriggersLeaveSelectWhenTheSticksTakeOver() {
        #expect(LibretroControllerInput.hotkeyButton(for: .l2, speedHotkeys: .selectTriggers) == .l2)
        #expect(LibretroControllerInput.hotkeyButton(for: .r2, speedHotkeys: .selectTriggers) == .r2)
        #expect(LibretroControllerInput.hotkeyButton(for: .l2, speedHotkeys: .thumbsticks) == nil)
        #expect(LibretroControllerInput.hotkeyButton(for: .r2, speedHotkeys: .thumbsticks) == nil)
        #expect(LibretroControllerInput.hotkeyButton(for: .l, speedHotkeys: .thumbsticks) == .l1)
        #expect(LibretroControllerInput.hotkeyButton(for: .r, speedHotkeys: .thumbsticks) == .r1)
    }

    @Test func aPadWithoutStickClicksKeepsTheTriggers() {
        #expect(SpeedHotkeys.thumbsticks.supported(hasStickClicks: false) == .selectTriggers)
        #expect(SpeedHotkeys.thumbsticks.supported(hasStickClicks: true) == .thumbsticks)
    }

    /// Only a pad with a touchpad has a choice, and it starts on the touchpad.
    @Test(arguments: [
        (SelectButton?.none, true, SelectButton.touchpad),
        (.standard, true, .standard),
        (.touchpad, true, .touchpad),
        (nil, false, .standard),
        (.touchpad, false, .standard),
    ])
    func selectFollowsThePadUntilChosen(chosen: SelectButton?, hasTouchpad: Bool, expected: SelectButton) {
        #expect(SelectButton.resolved(chosen: chosen, hasTouchpad: hasTouchpad) == expected)
    }

    @Test func remembersTheChosenSelectButton() throws {
        let suite = "SelectButtonTests"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UserDefaultsSelectButtonPreferenceStore(userDefaults: defaults)
        #expect(store.chosen == nil)
        store.chosen = .standard
        #expect(UserDefaultsSelectButtonPreferenceStore(userDefaults: defaults).chosen == .standard)
    }

    /// The labels follow the pad in hand, whatever profile was picked.
    @Test func theHotkeyListNamesTheSelectButtonInUse() {
        #expect(SelectButton.touchpad.hotkeyLabel(hasTouchpad: true) == "TOUCHPAD")
        #expect(SelectButton.standard.hotkeyLabel(hasTouchpad: true) == "SHARE")
        #expect(SelectButton.standard.hotkeyLabel(hasTouchpad: false) == "SELECT")

        let rows = TVHotkeyReference.rows(for: .xbox, speedHotkeys: .thumbsticks, selectLabel: "TOUCHPAD")
        #expect(rows.map(\.combo) == ["TOUCHPAD+RB", "TOUCHPAD+LB", "RS (hold)", "LS (hold)", "MENU"])
    }

    /// A pad without a touchpad must never lose its Select.
    @Test func selectFallsBackToTheOwnButtonWithoutATouchpad() throws {
        let pad = try #require(GCController.withExtendedGamepad().extendedGamepad)
        #expect(pad.touchpadClick == nil)
        #expect(pad.selectElement(for: .touchpad) === pad.buttonOptions)
        #expect(pad.selectElement(for: .standard) === pad.buttonOptions)
    }

    @Test func speedHotkeysKeepTheOldButtonsUntilChanged() throws {
        let suite = "SpeedHotkeysTests"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UserDefaultsSpeedHotkeysPreferenceStore(userDefaults: defaults)
        #expect(store.current == .selectTriggers)
        store.current = .thumbsticks
        #expect(UserDefaultsSpeedHotkeysPreferenceStore(userDefaults: defaults).current == .thumbsticks)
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
