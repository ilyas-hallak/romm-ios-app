import Foundation
import Testing
@testable import romm

struct ControllerProfileTests {
    @Test(arguments: [
        ("DualShock 4", nil, ControllerLayout?.some(.playStation)),
        ("DualSense", "DualSense Wireless Controller", .playStation),
        ("Xbox One", "Xbox Wireless Controller", .xbox),
        ("Switch Pro Controller", "Pro Controller", .nintendo),
        ("Nintendo Switch Joy-Con (L/R)", "Joy-Con (L/R)", .nintendo),
        ("HID", "Xbox Wireless Controller", .xbox),
        ("HID", "Pro Controller", .nintendo),
        ("MFi", "8BitDo SN30 Pro", nil),
        ("HID", nil, nil),
    ])
    func detectsTheFamilyFromCategoryAndVendor(category: String, vendor: String?, expected: ControllerLayout?) {
        #expect(ControllerLayout.detect(productCategory: category, vendorName: vendor) == expected)
    }

    @Test func automaticFollowsThePadAndFallsBackToXbox() {
        #expect(ControllerProfile.automatic.layout(detected: .nintendo) == .nintendo)
        #expect(ControllerProfile.automatic.layout(detected: .playStation) == .playStation)
        #expect(ControllerProfile.automatic.layout(detected: nil) == .xbox)
    }

    @Test(arguments: [
        (ControllerProfile.xbox, ControllerLayout.xbox),
        (.playStation, .playStation),
        (.nintendo, .nintendo),
    ])
    func aPickedProfileWinsOverThePad(profile: ControllerProfile, expected: ControllerLayout) {
        for detected in [ControllerLayout?.none] + ControllerLayout.allCases.map(Optional.some) {
            #expect(profile.layout(detected: detected) == expected)
        }
    }

    @Test func steppingWrapsAroundBothWays() {
        #expect(ControllerProfile.automatic.stepped(by: 1) == .xbox)
        #expect(ControllerProfile.nintendo.stepped(by: 1) == .automatic)
        #expect(ControllerProfile.automatic.stepped(by: -1) == .nintendo)
    }

    @Test(arguments: [
        (ControllerLayout.xbox, "a.circle", "b.circle", "LB + RB"),
        (.playStation, "xmark.circle", "circle.circle", "L1 + R1"),
        (.nintendo, "a.circle", "b.circle", "L + R"),
    ])
    func symbolsFollowTheLayout(layout: ControllerLayout, confirm: String, back: String, shoulders: String) {
        #expect(layout.confirmSymbol == confirm)
        #expect(layout.backSymbol == back)
        #expect(layout.shoulderButtons == shoulders)
    }

    @Test func onlyTheNintendoLayoutSwapsFaceButtons() {
        #expect(ControllerLayout.nintendo.swapsFaceButtons)
        #expect(!ControllerLayout.xbox.swapsFaceButtons)
        #expect(!ControllerLayout.playStation.swapsFaceButtons)
    }
}

struct UserDefaultsControllerProfilePreferenceStoreTests {
    private let defaults: UserDefaults

    init() {
        let suite = "ControllerProfileTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
    }

    @Test func startsOnAutomatic() {
        #expect(UserDefaultsControllerProfilePreferenceStore(userDefaults: defaults).profile == .automatic)
    }

    @Test func theOldSwapSwitchBecomesNintendo() {
        defaults.set(true, forKey: "emulator.gamepad.swapFaceButtons")
        #expect(UserDefaultsControllerProfilePreferenceStore(userDefaults: defaults).profile == .nintendo)
    }

    @Test func aPickedProfileWinsOverTheOldSwitch() {
        defaults.set(true, forKey: "emulator.gamepad.swapFaceButtons")
        let store = UserDefaultsControllerProfilePreferenceStore(userDefaults: defaults)
        store.profile = .playStation
        #expect(UserDefaultsControllerProfilePreferenceStore(userDefaults: defaults).profile == .playStation)
    }

    /// Gameplay bindings only ever follow the detected pad: a forced profile
    /// must not re-mirror a pad that was never mirrored to begin with, or a
    /// running game would read its buttons wrong.
    @Test func swapFollowsOnlyThePadNeverTheProfile() {
        let store = UserDefaultsControllerProfilePreferenceStore(userDefaults: defaults)
        #expect(store.swapsFaceButtons(detected: .nintendo))
        #expect(!store.swapsFaceButtons(detected: .xbox))
        store.profile = .nintendo
        // Forced nintendo on an actually-detected PlayStation pad: the pad
        // itself isn't mirrored, so gameplay must stay unswapped.
        #expect(!store.swapsFaceButtons(detected: .playStation))
    }

    @Test func theSwapFlipsWhateverThePadDoesAndStartsOff() {
        let store = UserDefaultsControllerProfilePreferenceStore(userDefaults: defaults)
        #expect(!store.isSwapped)
        store.isSwapped = true
        #expect(store.swapsFaceButtons(detected: .xbox))
        #expect(!store.swapsFaceButtons(detected: .nintendo))
    }

    @Test func aMigratedNintendoProfileKeepsTheSwapOff() {
        defaults.set(true, forKey: "emulator.gamepad.swapFaceButtons")
        let store = UserDefaultsControllerProfilePreferenceStore(userDefaults: defaults)
        #expect(store.profile == .nintendo)
        #expect(!store.isSwapped)
        // Gameplay bindings follow the pad (an Xbox pad isn't mirrored)...
        #expect(!store.swapsFaceButtons(detected: .xbox))
        // ...but the menu still confirms on the right, like the old switch did.
        #expect(store.confirmsOnTheRight(detected: .xbox))
    }

    /// The menu's confirm position follows the chosen profile alone, however
    /// the pad answers `swapsFaceButtons`. Covers every profile against every
    /// detected family (Switch Pro/Joy-Con -> nintendo, DualSense/DualShock ->
    /// playStation, an Xbox pad -> xbox), with and without the manual swap on
    /// top, reproducing Ilyas's bug report: PlayStation profile forced on a
    /// physically-connected Switch Pro must still confirm at the bottom.
    @Test(arguments: [
        // (profile, detected, isSwapped, confirmsOnTheRight)
        (ControllerProfile.automatic, ControllerLayout?.some(.nintendo), false, true),
        (.automatic, .xbox, false, false),
        (.automatic, .playStation, false, false),
        (.automatic, nil, false, false),
        (.xbox, .nintendo, false, false),
        (.playStation, .nintendo, false, false),
        (.nintendo, .xbox, false, true),
        (.nintendo, .playStation, false, true),
        (.xbox, .xbox, true, true),
        (.nintendo, .nintendo, true, false),
    ])
    func confirmFollowsOnlyTheProfileNeverThePad(
        profile: ControllerProfile,
        detected: ControllerLayout?,
        isSwapped: Bool,
        expectedConfirmOnTheRight: Bool
    ) {
        let store = UserDefaultsControllerProfilePreferenceStore(userDefaults: defaults)
        store.profile = profile
        store.isSwapped = isSwapped
        #expect(store.confirmsOnTheRight(detected: detected) == expectedConfirmOnTheRight)
    }
}
