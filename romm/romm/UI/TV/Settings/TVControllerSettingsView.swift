//
//  TVControllerSettingsView.swift
//  romm-tv
//

import GameController
import SwiftUI

struct TVControllerSettingsView: View {
    let controllerProfilePreference: PControllerProfilePreference
    let analogSticksPreference: PAnalogSticksPreference
    let rumblePreference: PRumblePreference
    let speedHotkeysPreference: PSpeedHotkeysPreference
    @State private var controllerProfile: ControllerProfile
    @State private var swapFaceButtons: Bool
    @State private var analogSticksEnabled: Bool
    @State private var rumbleEnabled: Bool
    @State private var rumbleIntensity: RumbleIntensity
    @State private var speedHotkeys: SpeedHotkeys
    @State private var connectedLayout: ControllerLayout?

    init(
        controllerProfilePreference: PControllerProfilePreference,
        analogSticksPreference: PAnalogSticksPreference,
        rumblePreference: PRumblePreference,
        speedHotkeysPreference: PSpeedHotkeysPreference
    ) {
        self.controllerProfilePreference = controllerProfilePreference
        self.analogSticksPreference = analogSticksPreference
        self.rumblePreference = rumblePreference
        self.speedHotkeysPreference = speedHotkeysPreference
        self._controllerProfile = State(initialValue: controllerProfilePreference.profile)
        self._swapFaceButtons = State(initialValue: controllerProfilePreference.isSwapped)
        self._analogSticksEnabled = State(initialValue: analogSticksPreference.isEnabled)
        self._rumbleEnabled = State(initialValue: rumblePreference.isEnabled)
        self._rumbleIntensity = State(initialValue: rumblePreference.intensity)
        self._speedHotkeys = State(initialValue: speedHotkeysPreference.current)
    }

    /// What the hotkey labels below follow: the profile's own layout, or the
    /// connected pad's while the profile is `automatic`.
    private var layout: ControllerLayout {
        controllerProfile.layout(detected: connectedLayout)
    }

    var body: some View {
        TVSettingsPage(title: "Controller") {
            // tvOS reads the pad itself outside a game.
            TVSettingsSection(
                footer: "Automatic picks the layout from the connected controller, the swap flips A/B and X/Y on top. Only affects games, menus use the system layout"
            ) {
                TVSettingsPickerRow(
                    title: "Controller Profile",
                    options: ControllerProfile.allCases,
                    selection: $controllerProfile,
                    optionTitle: \.title
                )
                .onChange(of: controllerProfile) { _, newValue in
                    controllerProfilePreference.profile = newValue
                }

                TVSettingsToggleRow(title: "Swap A/B and X/Y", isOn: $swapFaceButtons)
                    .onChange(of: swapFaceButtons) { _, newValue in
                        controllerProfilePreference.isSwapped = newValue
                    }
            }

            // A running session already picks the analog switch up live
            // (see `TVPauseMenuView`); this screen is reached from outside
            // a game, so both toggles only take effect on the next start.
            TVSettingsSection(
                header: "DualShock (PlayStation)",
                footer: "Lets PlayStation games use both analog sticks and controller rumble. Applies on next start, or right away from the in-game Settings menu for analog sticks"
            ) {
                TVSettingsToggleRow(title: "Analog Sticks", isOn: $analogSticksEnabled)
                    .onChange(of: analogSticksEnabled) { _, newValue in
                        analogSticksPreference.isEnabled = newValue
                    }
                TVSettingsToggleRow(title: "Rumble", isOn: $rumbleEnabled)
                    .onChange(of: rumbleEnabled) { _, newValue in
                        rumblePreference.isEnabled = newValue
                    }
                TVSettingsPickerRow(
                    title: "Rumble Intensity",
                    options: RumbleIntensity.allCases,
                    selection: $rumbleIntensity,
                    optionTitle: \.displayName
                )
                .disabled(!rumbleEnabled)
                .onChange(of: rumbleIntensity) { _, newValue in
                    rumblePreference.intensity = newValue
                }
            }

            TVSettingsSection(
                header: "In-Game Hotkeys",
                footer: speedHotkeysFooter
            ) {
                TVSettingsPickerRow(
                    title: "Rewind & Fast Forward",
                    options: SpeedHotkeys.allCases,
                    selection: $speedHotkeys,
                    optionTitle: { $0.title(for: layout) }
                )
                .onChange(of: speedHotkeys) { _, newValue in
                    speedHotkeysPreference.current = newValue
                }
                ForEach(TVHotkeyReference.rows(for: layout, speedHotkeys: speedHotkeys).dropLast()) { row in
                    TVSettingsInfoRow(title: row.combo, value: row.title)
                }
            }
        }
        .onAppear { connectedLayout = Self.detectConnectedLayout() }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in
            connectedLayout = Self.detectConnectedLayout()
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in
            connectedLayout = Self.detectConnectedLayout()
        }
    }

    private var speedHotkeysFooter: String {
        let select = "Hold Select and press the other button. A short Select press on its own still reaches the game"
        guard speedHotkeys == .thumbsticks else { return select }
        return select + ". Clicking the sticks no longer reaches the game"
    }

    /// The Pause/Back row (the Menu button) belongs on the quick menu's
    /// hotkey bar but not here, it's a system press, not a setting.
    private static func detectConnectedLayout() -> ControllerLayout? {
        GCController.controllers().lazy.compactMap { ControllerLayout.detect($0) }.first
    }
}
