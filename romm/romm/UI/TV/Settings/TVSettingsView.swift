//
//  TVSettingsView.swift
//  romm-tv
//
//  Root of Settings: a grouped list of categories, each pushing to its own
//  screen, matching the tvOS Settings app instead of one long scrolling page.
//

import SwiftUI

struct TVSettingsView: View {
    let controllerProfilePreference: PControllerProfilePreference
    let platformVisibilityPreference: PTVPlatformVisibilityPreference
    let dependencies: TVDependencies
    let onLogOut: () -> Void
    @StateObject private var cloudSyncSettings = CloudSaveSyncSettings.shared
    @State private var controllerProfile: ControllerProfile
    @State private var showOnlyPlayablePlatforms: Bool

    init(
        controllerProfilePreference: PControllerProfilePreference,
        platformVisibilityPreference: PTVPlatformVisibilityPreference,
        dependencies: TVDependencies,
        onLogOut: @escaping () -> Void
    ) {
        self.controllerProfilePreference = controllerProfilePreference
        self.platformVisibilityPreference = platformVisibilityPreference
        self.dependencies = dependencies
        self.onLogOut = onLogOut
        self._controllerProfile = State(initialValue: controllerProfilePreference.profile)
        self._showOnlyPlayablePlatforms = State(initialValue: platformVisibilityPreference.showOnlyPlayablePlatforms)
    }

    private var setupConfiguration: SetupConfiguration? {
        dependencies.setupRepository.getSetupConfiguration()
    }

    var body: some View {
        TVSettingsPage(title: "Settings") {
            TVSettingsSection {
                TVSettingsLinkRow(title: "Controller", value: controllerProfile.title) {
                    TVControllerSettingsView(
                        controllerProfilePreference: controllerProfilePreference,
                        analogSticksPreference: dependencies.analogSticksPreference,
                        rumblePreference: dependencies.rumblePreference,
                        speedHotkeysPreference: dependencies.speedHotkeysPreference,
                        selectButtonPreference: dependencies.selectButtonPreference,
                        controlsHintPreference: dependencies.controlsHintPreference
                    )
                }
                TVSettingsLinkRow(
                    title: "Display & Library",
                    value: showOnlyPlayablePlatforms ? "Playable Only" : "All Platforms"
                ) {
                    TVDisplayLibrarySettingsView(
                        platformVisibilityPreference: platformVisibilityPreference,
                        rewindPreference: dependencies.rewindPreference,
                        experimentalN64Preference: dependencies.experimentalN64Preference
                    )
                }
                if dependencies.streamingOffer.belongsInSettings {
                    TVSettingsLinkRow(title: "Streaming", value: dependencies.streamingOffer.isEnabled ? "On" : "Off") {
                        TVStreamingSettingsView(
                            offer: dependencies.streamingOffer, preferences: dependencies.streamingPreferences
                        )
                    }
                }
                TVSettingsLinkRow(title: "BIOS") {
                    TVBIOSSettingsView(
                        useCase: dependencies.biosSync,
                        availability: dependencies.platformCores.availability
                    )
                }
            }

            TVSettingsSection {
                TVSettingsLinkRow(title: "Saves & Storage", value: cloudSyncSettings.isEnabled ? "Sync On" : "Sync Off") {
                    TVSavesStorageSettingsView(
                        localROMRepository: dependencies.localROMRepository,
                        localDeviceManager: dependencies.localDeviceManager
                    )
                }
            }

            TVSettingsSection {
                TVSettingsLinkRow(title: "Server & Account", value: setupConfiguration?.username) {
                    TVServerAccountSettingsView(
                        serverURL: setupConfiguration?.serverURL,
                        username: setupConfiguration?.username,
                        onLogOut: onLogOut
                    )
                }
                TVSettingsLinkRow(title: "About") {
                    TVAboutView(
                        serverURL: setupConfiguration?.serverURL,
                        apiClient: dependencies.apiClient
                    )
                }
            }
        }
        .task { await dependencies.streamingOffer.refresh() }
        .onAppear {
            // Refreshes the trailing values after a pushed screen changed a
            // preference, since these stores aren't observable.
            controllerProfile = controllerProfilePreference.profile
            showOnlyPlayablePlatforms = platformVisibilityPreference.showOnlyPlayablePlatforms
        }
    }
}
