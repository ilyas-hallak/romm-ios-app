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
    let selectButtonPreference: PSelectButtonPreference
    let controlsHintPreference: PControlsHintPreference
    @State private var controllerProfile: ControllerProfile
    @State private var swapFaceButtons: Bool
    @State private var analogSticksEnabled: Bool
    @State private var rumbleEnabled: Bool
    @State private var rumbleIntensity: RumbleIntensity
    @State private var speedHotkeys: SpeedHotkeys
    @State private var chosenSelect: SelectButton?
    @State private var showsControlsHint: Bool
    @State private var pad = ConnectedPad.notConnected
    @State private var offersSelectButton = false

    init(
        controllerProfilePreference: PControllerProfilePreference,
        analogSticksPreference: PAnalogSticksPreference,
        rumblePreference: PRumblePreference,
        speedHotkeysPreference: PSpeedHotkeysPreference,
        selectButtonPreference: PSelectButtonPreference,
        controlsHintPreference: PControlsHintPreference
    ) {
        self.controllerProfilePreference = controllerProfilePreference
        self.analogSticksPreference = analogSticksPreference
        self.rumblePreference = rumblePreference
        self.speedHotkeysPreference = speedHotkeysPreference
        self.selectButtonPreference = selectButtonPreference
        self.controlsHintPreference = controlsHintPreference
        self._controllerProfile = State(initialValue: controllerProfilePreference.profile)
        self._swapFaceButtons = State(initialValue: controllerProfilePreference.isSwapped)
        self._analogSticksEnabled = State(initialValue: analogSticksPreference.isEnabled)
        self._rumbleEnabled = State(initialValue: rumblePreference.isEnabled)
        self._rumbleIntensity = State(initialValue: rumblePreference.intensity)
        self._speedHotkeys = State(initialValue: speedHotkeysPreference.current)
        self._chosenSelect = State(initialValue: selectButtonPreference.chosen)
        self._showsControlsHint = State(initialValue: controlsHintPreference.isEnabled)
    }

    /// What the hotkey labels below follow: the profile's own layout, or the
    /// connected pad's while the profile is `automatic`.
    private var layout: ControllerLayout {
        controllerProfile.layout(detected: pad.layout)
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
                if offersSelectButton {
                    TVSettingsPickerRow(
                        title: "Select Button",
                        options: SelectButton.allCases,
                        selection: Binding(
                            get: { .resolved(chosen: chosenSelect, hasTouchpad: true) },
                            set: { chosenSelect = $0 }
                        ),
                        optionTitle: \.title
                    )
                    .onChange(of: chosenSelect) { _, newValue in
                        selectButtonPreference.chosen = newValue
                    }
                }
                TVSettingsPickerRow(
                    title: "Rewind & Fast Forward",
                    options: SpeedHotkeys.allCases,
                    selection: $speedHotkeys,
                    optionTitle: { $0.title(for: layout) }
                )
                .onChange(of: speedHotkeys) { _, newValue in
                    speedHotkeysPreference.current = newValue
                }
                TVSettingsToggleRow(title: "Show Controls at Game Start", isOn: $showsControlsHint)
                    .onChange(of: showsControlsHint) { _, newValue in
                        controlsHintPreference.isEnabled = newValue
                    }
                // Without the Pause/Back row, that is a system press, not a setting.
                ForEach(TVHotkeyReference.rows(for: layout, speedHotkeys: usedSpeedHotkeys, selectLabel: selectLabel).dropLast()) { row in
                    TVSettingsInfoRow(title: row.combo, value: row.title)
                }
            }
        }
        .onAppear {
            readPreferences()
            readConnectedPad()
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in
            readConnectedPad()
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in
            readConnectedPad()
        }
    }

    private var speedHotkeysFooter: String {
        let select = "Hold Select and press the other button. A short Select press on its own still reaches the game"
        guard speedHotkeys == .thumbsticks else { return select }
        guard pad.hasStickClicks else { return select + ". The sticks of this controller cannot be clicked, so it keeps using Select" }
        return select + ". Clicking the sticks no longer reaches the game"
    }

    private var usedSpeedHotkeys: SpeedHotkeys {
        speedHotkeys.supported(hasStickClicks: pad.hasStickClicks)
    }

    private var selectButton: SelectButton {
        .resolved(chosen: chosenSelect, hasTouchpad: pad.hasTouchpad)
    }

    private var selectLabel: String { selectButton.label(hasTouchpad: pad.hasTouchpad) }

    /// The page stays alive behind another tab, where the in-game menu can change all of these.
    private func readPreferences() {
        controllerProfile = controllerProfilePreference.profile
        swapFaceButtons = controllerProfilePreference.isSwapped
        analogSticksEnabled = analogSticksPreference.isEnabled
        speedHotkeys = speedHotkeysPreference.current
        chosenSelect = selectButtonPreference.chosen
        showsControlsHint = controlsHintPreference.isEnabled
    }

    /// The first pad in the list is player one, as in a game.
    private func readConnectedPad() {
        pad = GCController.controllers().first { $0.extendedGamepad != nil }.map(ConnectedPad.init) ?? .notConnected
        offersSelectButton = ConnectedPad.isTouchpadConnected
    }
}
