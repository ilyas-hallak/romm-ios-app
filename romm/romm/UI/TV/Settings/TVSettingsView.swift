//
//  TVSettingsView.swift
//  romm-tv
//

import SwiftUI

struct TVSettingsView: View {
    let accountLabel: String?
    let controllerProfilePreference: PControllerProfilePreference
    let platformVisibilityPreference: PTVPlatformVisibilityPreference
    let dependencies: TVDependencies
    let onLogOut: () -> Void
    @StateObject private var cloudSyncSettings = CloudSaveSyncSettings.shared
    @State private var showConfirmation = false
    @State private var controllerProfile: ControllerProfile
    @State private var swapFaceButtons: Bool
    @State private var showOnlyPlayablePlatforms: Bool

    init(
        accountLabel: String?,
        controllerProfilePreference: PControllerProfilePreference,
        platformVisibilityPreference: PTVPlatformVisibilityPreference,
        dependencies: TVDependencies,
        onLogOut: @escaping () -> Void
    ) {
        self.accountLabel = accountLabel
        self.controllerProfilePreference = controllerProfilePreference
        self.platformVisibilityPreference = platformVisibilityPreference
        self.dependencies = dependencies
        self.onLogOut = onLogOut
        self._controllerProfile = State(initialValue: controllerProfilePreference.profile)
        self._swapFaceButtons = State(initialValue: controllerProfilePreference.isSwapped)
        self._showOnlyPlayablePlatforms = State(initialValue: platformVisibilityPreference.showOnlyPlayablePlatforms)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RommSpacing.sectionSpacing) {
                VStack(alignment: .leading, spacing: RommSpacing.cardSpacing) {
                    Text("Account")
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)

                    if let accountLabel {
                        Label(accountLabel, systemImage: "person.circle.fill")
                            .font(RommTypography.body)
                    }

                    Button("Sign Out", role: .destructive) { showConfirmation = true }
                        .buttonStyle(.bordered)
                }

                VStack(alignment: .leading, spacing: RommSpacing.cardSpacing) {
                    Text("Controller")
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)

                    Menu {
                        Picker("Controller Profile", selection: $controllerProfile) {
                            ForEach(ControllerProfile.allCases) { profile in
                                Text(profile.title).tag(profile)
                            }
                        }
                    } label: {
                        HStack {
                            Text("Controller Profile")
                            Spacer()
                            Text(controllerProfile.title)
                                .foregroundStyle(.secondary)
                        }
                        .font(RommTypography.body)
                        // The menu button adds its own padding, this lines it
                        // up with the 700 point toggles below.
                        .frame(maxWidth: 640)
                    }
                    .onChange(of: controllerProfile) { _, newValue in
                        controllerProfilePreference.profile = newValue
                    }

                    Toggle("Swap A/B and X/Y", isOn: $swapFaceButtons)
                        .font(RommTypography.body)
                        .tint(RommColors.accent)
                        .frame(maxWidth: 700, alignment: .leading)
                        .onChange(of: swapFaceButtons) { _, newValue in
                            controllerProfilePreference.isSwapped = newValue
                        }

                    // tvOS reads the pad itself outside a game.
                    Text("Automatic picks the layout from the connected controller, the swap flips A/B and X/Y on top. Only affects games, menus use the system layout")
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: RommSpacing.cardSpacing) {
                    Text("Saves")
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)

                    Toggle("Cloud Save Sync", isOn: $cloudSyncSettings.isEnabled)
                        .font(RommTypography.body)
                        .tint(RommColors.accent)
                        .frame(maxWidth: 700, alignment: .leading)
                }

                VStack(alignment: .leading, spacing: RommSpacing.cardSpacing) {
                    Text("Library")
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)

                    Toggle("Show only platforms that play on Apple TV", isOn: $showOnlyPlayablePlatforms)
                        .font(RommTypography.body)
                        .tint(RommColors.accent)
                        .frame(maxWidth: 700, alignment: .leading)
                        .onChange(of: showOnlyPlayablePlatforms) { _, newValue in
                            platformVisibilityPreference.showOnlyPlayablePlatforms = newValue
                        }
                }

                VStack(alignment: .leading, spacing: RommSpacing.cardSpacing) {
                    Text("App")
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)

                    NavigationLink {
                        TVBIOSSettingsView(
                            useCase: dependencies.biosSync,
                            availability: dependencies.platformCores.availability
                        )
                    } label: {
                        TVSettingsNavRowLabel(title: "BIOS Files", systemImage: "cpu")
                    }
                    .buttonStyle(.bordered)

                    NavigationLink {
                        TVLicensesView()
                    } label: {
                        TVSettingsNavRowLabel(title: "Licenses", systemImage: "doc.text")
                    }
                    .buttonStyle(.bordered)

                    NavigationLink {
                        TVImageCacheSettingsView()
                    } label: {
                        TVSettingsNavRowLabel(title: "Image Cache", systemImage: "photo.stack")
                    }
                    .buttonStyle(.bordered)

                    NavigationLink {
                        TVAboutView(
                            serverURL: dependencies.setupRepository.getSetupConfiguration()?.serverURL,
                            apiClient: dependencies.apiClient
                        )
                    } label: {
                        TVSettingsNavRowLabel(title: "About", systemImage: "info.circle")
                    }
                    .buttonStyle(.bordered)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, RommSpacing.screenMarginHorizontal)
            .padding(.vertical, RommSpacing.screenMarginVertical)
        }
        .background(RommColors.background)
        .confirmationDialog(
            "Sign out of this RomM server?",
            isPresented: $showConfirmation,
            titleVisibility: .visible
        ) {
            Button("Sign Out", role: .destructive) { onLogOut() }
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// A settings row that pushes to another screen, styled to match the
/// Sign Out / toggle rows on this screen instead of a card.
struct TVSettingsNavRowLabel: View {
    let title: String
    let systemImage: String

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(RommTypography.body)
            .frame(maxWidth: 700, alignment: .leading)
    }
}
