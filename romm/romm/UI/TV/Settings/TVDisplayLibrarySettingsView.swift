//
//  TVDisplayLibrarySettingsView.swift
//  romm-tv
//

import SwiftUI

struct TVDisplayLibrarySettingsView: View {
    let platformVisibilityPreference: PTVPlatformVisibilityPreference
    let rewindPreference: PRewindPreference
    @State private var showOnlyPlayablePlatforms: Bool
    @State private var rewindEnabled: Bool

    init(
        platformVisibilityPreference: PTVPlatformVisibilityPreference,
        rewindPreference: PRewindPreference
    ) {
        self.platformVisibilityPreference = platformVisibilityPreference
        self.rewindPreference = rewindPreference
        self._showOnlyPlayablePlatforms = State(initialValue: platformVisibilityPreference.showOnlyPlayablePlatforms)
        self._rewindEnabled = State(initialValue: rewindPreference.isEnabled)
    }

    var body: some View {
        List {
            Section {
                TVSettingsToggleRow(title: "Show only platforms that play on Apple TV", isOn: $showOnlyPlayablePlatforms)
                    .onChange(of: showOnlyPlayablePlatforms) { _, newValue in
                        platformVisibilityPreference.showOnlyPlayablePlatforms = newValue
                    }
            }

            Section {
                TVSettingsToggleRow(title: "Rewind (PS1)", isOn: $rewindEnabled)
                    .onChange(of: rewindEnabled) { _, newValue in
                        rewindPreference.isEnabled = newValue
                    }
            } footer: {
                Text("Hold the rewind button to step back through the last few seconds of play. Off frees the memory it buffers.")
            }

            // A future global PS1 resolution default (enhanced vs native) hooks in
            // here as its own section, once it exists alongside the per-ROM toggle.
        }
        .background(RommColors.background)
    }
}
