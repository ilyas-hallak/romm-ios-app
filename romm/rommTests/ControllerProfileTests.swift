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

    @Test func swapFollowsTheProfileAndThePad() {
        let store = UserDefaultsControllerProfilePreferenceStore(userDefaults: defaults)
        #expect(store.swapsFaceButtons(detected: .nintendo))
        #expect(!store.swapsFaceButtons(detected: .xbox))
        store.profile = .nintendo
        #expect(store.swapsFaceButtons(detected: .playStation))
    }

    @Test func theSwapFlipsWhateverTheProfileDoesAndStartsOff() {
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
        #expect(store.swapsFaceButtons(detected: .xbox))
    }
}
