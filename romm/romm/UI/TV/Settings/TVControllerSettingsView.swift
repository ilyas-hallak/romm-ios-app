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
    @State private var controllerProfile: ControllerProfile
    @State private var swapFaceButtons: Bool
    @State private var analogSticksEnabled: Bool
    @State private var rumbleEnabled: Bool
    @State private var rumbleIntensity: RumbleIntensity
    @State private var connectedLayout: ControllerLayout?

    init(
        controllerProfilePreference: PControllerProfilePreference,
        analogSticksPreference: PAnalogSticksPreference,
        rumblePreference: PRumblePreference
    ) {
        self.controllerProfilePreference = controllerProfilePreference
        self.analogSticksPreference = analogSticksPreference
        self.rumblePreference = rumblePreference
        self._controllerProfile = State(initialValue: controllerProfilePreference.profile)
        self._swapFaceButtons = State(initialValue: controllerProfilePreference.isSwapped)
        self._analogSticksEnabled = State(initialValue: analogSticksPreference.isEnabled)
        self._rumbleEnabled = State(initialValue: rumblePreference.isEnabled)
        self._rumbleIntensity = State(initialValue: rumblePreference.intensity)
    }

    /// What the hotkey labels below follow: the profile's own layout, or the
    /// connected pad's while the profile is `automatic`.
    private var layout: ControllerLayout {
        controllerProfile.layout(detected: connectedLayout)
    }

    var body: some View {
        List {
            Section {
                Menu {
                    Picker("Controller Profile", selection: $controllerProfile) {
                        ForEach(ControllerProfile.allCases) { profile in
                            Text(profile.title).tag(profile)
                        }
                    }
                } label: {
                    TVSettingsRowLabel(title: "Controller Profile", value: controllerProfile.title)
                }
                .onChange(of: controllerProfile) { _, newValue in
                    controllerProfilePreference.profile = newValue
                }

                TVSettingsToggleRow(title: "Swap A/B and X/Y", isOn: $swapFaceButtons)
                    .onChange(of: swapFaceButtons) { _, newValue in
                        controllerProfilePreference.isSwapped = newValue
                    }
            } footer: {
                // tvOS reads the pad itself outside a game.
                Text("Automatic picks the layout from the connected controller, the swap flips A/B and X/Y on top. Only affects games, menus use the system layout")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                TVSettingsToggleRow(title: "Analog Sticks", isOn: $analogSticksEnabled)
                    .onChange(of: analogSticksEnabled) { _, newValue in
                        analogSticksPreference.isEnabled = newValue
                    }
                TVSettingsToggleRow(title: "Rumble", isOn: $rumbleEnabled)
                    .onChange(of: rumbleEnabled) { _, newValue in
                        rumblePreference.isEnabled = newValue
                    }
                Menu {
                    Picker("Rumble Intensity", selection: $rumbleIntensity) {
                        ForEach(RumbleIntensity.allCases) { intensity in
                            Text(intensity.displayName).tag(intensity)
                        }
                    }
                } label: {
                    TVSettingsRowLabel(title: "Rumble Intensity", value: rumbleIntensity.displayName)
                }
                .disabled(!rumbleEnabled)
                .onChange(of: rumbleIntensity) { _, newValue in
                    rumblePreference.intensity = newValue
                }
            } header: {
                Text("DualShock (PlayStation)")
            } footer: {
                // A running session already picks the analog switch up live
                // (see `TVPauseMenuView`); this screen is reached from outside
                // a game, so both toggles only take effect on the next start.
                Text("Lets PlayStation games use both analog sticks and controller rumble. Applies on next start, or right away from the in-game Settings menu for analog sticks")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(TVHotkeyReference.rows(for: layout).dropLast()) { row in
                    TVSettingsRowLabel(title: row.combo, value: row.title)
                }
            } header: {
                Text("In-Game Hotkeys")
            } footer: {
                Text("Hold Select and press the other button. A short Select press on its own still reaches the game")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .background(RommColors.background)
        .onAppear { connectedLayout = Self.detectConnectedLayout() }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in
            connectedLayout = Self.detectConnectedLayout()
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in
            connectedLayout = Self.detectConnectedLayout()
        }
    }

    /// The Pause/Back row (the Menu button) belongs on the quick menu's
    /// hotkey bar but not here, it's a system press, not a setting.
    private static func detectConnectedLayout() -> ControllerLayout? {
        GCController.controllers().lazy.compactMap { ControllerLayout.detect($0) }.first
    }
}
