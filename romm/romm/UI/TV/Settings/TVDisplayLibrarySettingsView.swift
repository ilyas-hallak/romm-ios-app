//
//  TVDisplayLibrarySettingsView.swift
//  romm-tv
//

import SwiftUI

struct TVDisplayLibrarySettingsView: View {
    let platformVisibilityPreference: PTVPlatformVisibilityPreference
    let rewindPreference: PRewindPreference
    let experimentalN64Preference: PExperimentalN64Preference
    @State private var showOnlyPlayablePlatforms: Bool
    @State private var rewindEnabled: Bool
    @State private var n64Enabled: Bool

    init(
        platformVisibilityPreference: PTVPlatformVisibilityPreference,
        rewindPreference: PRewindPreference,
        experimentalN64Preference: PExperimentalN64Preference
    ) {
        self.platformVisibilityPreference = platformVisibilityPreference
        self.rewindPreference = rewindPreference
        self.experimentalN64Preference = experimentalN64Preference
        self._showOnlyPlayablePlatforms = State(initialValue: platformVisibilityPreference.showOnlyPlayablePlatforms)
        self._rewindEnabled = State(initialValue: rewindPreference.isEnabled)
        self._n64Enabled = State(initialValue: experimentalN64Preference.isEnabled)
    }

    var body: some View {
        TVSettingsPage(title: "Display & Library") {
            TVSettingsSection {
                TVSettingsToggleRow(title: "Show only platforms that play on Apple TV", isOn: $showOnlyPlayablePlatforms)
                    .onChange(of: showOnlyPlayablePlatforms) { _, newValue in
                        platformVisibilityPreference.showOnlyPlayablePlatforms = newValue
                    }
            }

            TVSettingsSection(
                footer: "Hold the rewind button to step back through the last few seconds of play. Off frees the memory it buffers."
            ) {
                TVSettingsToggleRow(title: "Rewind (PS1)", isOn: $rewindEnabled)
                    .onChange(of: rewindEnabled) { _, newValue in
                        rewindPreference.isEnabled = newValue
                    }
            }

            TVSettingsSection(
                footer: "Plays Nintendo 64 games on Apple TV. Some games may run slowly or show graphics glitches."
            ) {
                TVSettingsToggleRow(title: "N64 (Experimental)", isOn: $n64Enabled)
                    .onChange(of: n64Enabled) { _, newValue in
                        experimentalN64Preference.isEnabled = newValue
                    }
            }

            // A future global PS1 resolution default (enhanced vs native) hooks in
            // here as its own section, once it exists alongside the per-ROM toggle.
        }
    }
}
