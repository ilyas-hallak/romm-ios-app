//
//  TVControllerSettingsView.swift
//  romm-tv
//

import SwiftUI

struct TVControllerSettingsView: View {
    let controllerProfilePreference: PControllerProfilePreference
    @State private var controllerProfile: ControllerProfile
    @State private var swapFaceButtons: Bool

    init(controllerProfilePreference: PControllerProfilePreference) {
        self.controllerProfilePreference = controllerProfilePreference
        self._controllerProfile = State(initialValue: controllerProfilePreference.profile)
        self._swapFaceButtons = State(initialValue: controllerProfilePreference.isSwapped)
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
        }
        .background(RommColors.background)
    }
}
