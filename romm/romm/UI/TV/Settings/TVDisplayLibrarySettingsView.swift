//
//  TVDisplayLibrarySettingsView.swift
//  romm-tv
//

import SwiftUI

struct TVDisplayLibrarySettingsView: View {
    let platformVisibilityPreference: PTVPlatformVisibilityPreference
    @State private var showOnlyPlayablePlatforms: Bool

    init(platformVisibilityPreference: PTVPlatformVisibilityPreference) {
        self.platformVisibilityPreference = platformVisibilityPreference
        self._showOnlyPlayablePlatforms = State(initialValue: platformVisibilityPreference.showOnlyPlayablePlatforms)
    }

    var body: some View {
        List {
            Section {
                TVSettingsToggleRow(title: "Show only platforms that play on Apple TV", isOn: $showOnlyPlayablePlatforms)
                    .onChange(of: showOnlyPlayablePlatforms) { _, newValue in
                        platformVisibilityPreference.showOnlyPlayablePlatforms = newValue
                    }
            }

            // A future global PS1 resolution default (enhanced vs native) hooks in
            // here as its own section, once it exists alongside the per-ROM toggle.
        }
        .background(RommColors.background)
    }
}
