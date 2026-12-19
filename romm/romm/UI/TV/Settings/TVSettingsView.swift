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
        List {
            NavigationLink {
                TVControllerSettingsView(
                    controllerProfilePreference: controllerProfilePreference,
                    analogSticksPreference: dependencies.analogSticksPreference,
                    rumblePreference: dependencies.rumblePreference
                )
            } label: {
                TVSettingsRowLabel(title: "Controller", value: controllerProfile.title)
            }

            NavigationLink {
                TVDisplayLibrarySettingsView(
                    platformVisibilityPreference: platformVisibilityPreference,
                    rewindPreference: dependencies.rewindPreference,
                    experimentalN64Preference: dependencies.experimentalN64Preference
                )
            } label: {
                TVSettingsRowLabel(
                    title: "Display & Library",
                    value: showOnlyPlayablePlatforms ? "Playable Only" : "All Platforms"
                )
            }

            NavigationLink {
                TVSavesStorageSettingsView(
                    localROMRepository: dependencies.localROMRepository,
                    localDeviceManager: dependencies.localDeviceManager
                )
            } label: {
                TVSettingsRowLabel(title: "Saves & Storage", value: cloudSyncSettings.isEnabled ? "Sync On" : "Sync Off")
            }

            NavigationLink {
                TVBIOSSettingsView(
                    useCase: dependencies.biosSync,
                    availability: dependencies.platformCores.availability
                )
            } label: {
                TVSettingsRowLabel(title: "BIOS")
            }

            NavigationLink {
                TVServerAccountSettingsView(
                    serverURL: setupConfiguration?.serverURL,
                    username: setupConfiguration?.username,
                    onLogOut: onLogOut
                )
            } label: {
                TVSettingsRowLabel(title: "Server & Account", value: setupConfiguration?.username)
            }

            NavigationLink {
                TVAboutView(
                    serverURL: setupConfiguration?.serverURL,
                    apiClient: dependencies.apiClient
                )
            } label: {
                TVSettingsRowLabel(title: "About")
            }
        }
        .background(RommColors.background)
        .onAppear {
            // Refreshes the trailing values after a pushed screen changed a
            // preference, since these stores aren't observable.
            controllerProfile = controllerProfilePreference.profile
            showOnlyPlayablePlatforms = platformVisibilityPreference.showOnlyPlayablePlatforms
        }
    }
}
