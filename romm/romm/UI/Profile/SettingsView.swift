//
//  SettingsView.swift
//  romm
//
//  Created by Ilyas Hallak on 07.08.25.
//

import SwiftUI

/// The app's own settings, plus signing out. Who is signed in, which server,
/// and the pages about the app live in ``AccountSheet``, which is also what
/// opens this screen.
struct SettingsView: View {
    @EnvironmentObject var appData: AppData
    @State private var profileViewModel = ProfileViewModel()
    @StateObject private var experimentalSettings = ExperimentalFeatureSettings.shared
    @StateObject private var cloudSyncSettings = CloudSaveSyncSettings.shared
    @State private var showingResetAlert = false
    private let enginePreference: PEmulatorEnginePreference = DefaultDependencyFactory.shared.enginePreference
    private let playTargetPreference: PPlayTargetPreference = DefaultDependencyFactory.shared.playTargetPreference
    /// Read on appear rather than computed, so coming back from the engine
    /// settings picks up a changed Play destination.
    @State private var playsOnDevice = false

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }
    
    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    /// The App Store build has no in-app engine, so its Emulator section only
    /// ever offers the external-app picker, always visible there. Everywhere
    /// else the in-app engine stays the TestFlight/Debug experiment it has been.
    private var showsEmulatorSection: Bool {
        #if APP_STORE
        return true
        #else
        return Bundle.main.isTestFlightBuild || Bundle.main.isDebugBuild
        #endif
    }

    /// True when Play runs the game here with a built-in engine, the only case
    /// a BIOS image is ever read. The web engine runs on the server, and an
    /// external app brings whatever it needs itself.
    ///
    /// The engine preference already coerces a stored `.web` away in builds
    /// without the web engine, so comparing against it is enough.
    private func refreshPlayDestination() {
        guard case .builtIn = playTargetPreference.current else {
            playsOnDevice = false
            return
        }
        playsOnDevice = enginePreference.current != .web
    }

    private var emulatorSectionFooter: String {
        #if APP_STORE
        return "Hand downloaded ROMs to an emulator app you already have to play them."
        #else
        return "Experimental: play ROMs directly in the app. Only available in TestFlight and Debug builds."
        #endif
    }
    
    var body: some View {
        @Bindable var profileVM = profileViewModel
        return List {
            // Platforms Section
            Section {
                Toggle(isOn: $profileVM.groupRomsByMetaId) {
                    HStack {
                        rowIcon("rectangle.stack")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Group ROMs")
                            Text("Group versions of the same ROM together in the gallery")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
            } header: {
                Text("Platforms")
            }

            // App Settings Section
            Section("App Settings") {
                UpdateAvailableRow()

                // Logging Configuration (TestFlight & Debug only)
                if Bundle.main.isTestFlightBuild || Bundle.main.isDebugBuild {
                    NavigationLink(destination: LoggingConfigurationView()) {
                        HStack {
                            rowIcon("doc.text.magnifyingglass")
                            Text("Logging Configuration")
                        }
                    }
                }

                NavigationLink(destination: ImageCacheSettingsView()) {
                    HStack {
                        rowIcon("photo.stack")
                        Text("Image Cache Settings")
                    }
                }

                NavigationLink(destination: LicensesView()) {
                    HStack {
                        rowIcon("doc.text")
                        Text("Licenses")
                    }
                }
            }

            // Emulator Section
            if showsEmulatorSection {
                Section {
                    #if APP_STORE
                    // No in-app engine to switch on, so this is just the door to
                    // picking (and setting up) an external emulator app.
                    NavigationLink(destination: EmulatorEngineSettingsView()) {
                        HStack {
                            Image(systemName: "gamecontroller")
                            Text("Emulator App")
                        }
                    }
                    #else
                    Toggle(isOn: $experimentalSettings.isEmulatorEnabled) {
                        HStack {
                            rowIcon("gamecontroller")
                            VStack(alignment: .leading, spacing: 2) {
                                Text("In-App Emulator")
                                Text("Plays ROMs directly in the app")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }

                    if experimentalSettings.isEmulatorEnabled {
                        NavigationLink(destination: EmulatorEngineSettingsView()) {
                            HStack {
                                rowIcon("cpu.fill")
                                Text("Emulator Engine")
                            }
                        }

                        // Only shown while a game actually runs here, the row
                        // means nothing for the web engine or an external app.
                        if playsOnDevice {
                            NavigationLink(destination: BIOSSettingsView()) {
                                HStack {
                                    rowIcon("cpu")
                                    Text("BIOS Files")
                                }
                            }
                        }

                        NavigationLink(destination: ControllerSkinsSettingsView()) {
                            HStack {
                                rowIcon("paintbrush.fill")
                                Text("Controller Skins")
                            }
                        }

                        NavigationLink(destination: ExternalDisplaySettingsView()) {
                            HStack {
                                rowIcon("tv")
                                Text("Play on TV")
                            }
                        }

                        NavigationLink(destination: SecondControllerSettingsView()) {
                            HStack {
                                Image(systemName: "gamecontroller")
                                Text("Second Controller")
                            }
                        }

                        Toggle(isOn: $cloudSyncSettings.isEnabled) {
                            HStack {
                                rowIcon("icloud.and.arrow.up")
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Cloud Save Sync")
                                    Text("Sync game saves and save states with the RomM server")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                    #endif
                } header: {
                    Text("Emulator")
                } footer: {
                    Text(emulatorSectionFooter)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            accountSection

            Section {
                VStack(spacing: 4) {
                    Text("v\(appVersion) (\(buildNumber))")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    HStack(spacing: 4) {
                        Text("From Bremen with")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Text("♥")
                            .font(.caption)
                            .foregroundColor(.green)
                    }

                    Link("Ilyas Hallak", destination: URL(string: "https://ilyashallak.de")!)
                        .font(.caption)
                        .foregroundColor(.blue)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("Settings")
        .onAppear {
            refreshPlayDestination()
            profileViewModel.refreshServerConnection()
        }
        .alert("Logout", isPresented: $profileViewModel.isLogoutConfirmationPresented) {
            logoutButtons
        } message: {
            Text(profileViewModel.logoutMessage)
        }
        .alert("Reset Configuration", isPresented: $showingResetAlert) {
            Button("Cancel", role: .cancel) { }
            Button("Reset", role: .destructive) {
                profileViewModel.restartSetup()
            }
        } message: {
            Text("This will delete all configuration settings including your server connection and credentials. You will be returned to the setup screen.")
        }
    }
}

extension SettingsView {
    @ViewBuilder
    private var logoutButtons: some View {
        if let summary = profileViewModel.logoutSummary, summary.hasAnythingToDelete {
            let data = summary.hasDownloads ? "downloads" : "saves"
            Button("Log out and keep \(data)") {
                Task { await profileViewModel.logout(deletingData: false) }
            }
            Button("Log out and delete \(data)", role: .destructive) {
                Task { await profileViewModel.logout(deletingData: true) }
            }
        } else {
            Button("Logout", role: .destructive) {
                Task { await profileViewModel.logout(deletingData: false) }
            }
        }
        Button("Cancel", role: .cancel) { }
    }

    /// The server addresses, signing out and starting over. Kept at the end,
    /// out of the way of the settings one changes more often.
    private var accountSection: some View {
        Section {
            if let connection = profileViewModel.serverConnection {
                serverRow(
                    title: "Server URL",
                    url: connection.primaryURL,
                    icon: "server.rack",
                    isInUse: connection.alternativeURL != nil && connection.activeEndpoint == .primary
                )

                NavigationLink(destination: AlternativeServerURLView()) {
                    serverRow(
                        title: "Alternative URL",
                        url: connection.alternativeURL,
                        icon: "arrow.triangle.branch",
                        isInUse: connection.activeEndpoint == .alternative
                    )
                }
            }

            Button(role: .destructive) {
                Task { await profileViewModel.prepareLogout() }
            } label: {
                HStack {
                    rowIcon("rectangle.portrait.and.arrow.right")
                    Text("Logout")
                }
                .foregroundStyle(.red)
            }

            if appData.currentConfiguration != nil {
                Button {
                    showingResetAlert = true
                } label: {
                    HStack {
                        rowIcon("arrow.clockwise")
                        Text("Reset Configuration")
                    }
                    .foregroundStyle(.orange)
                }
            }
        } header: {
            Text("RomM account")
        } footer: {
            if profileViewModel.serverConnection != nil {
                Text("When the server URL can't be reached, the app switches to the alternative URL, for example a local address at home and a public one on the go.")
            }
        }
    }

    /// One width for every symbol, so the titles line up.
    private func rowIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .frame(width: 28)
    }

    private func serverRow(title: LocalizedStringKey, url: String?, icon: String, isInUse: Bool) -> some View {
        HStack {
            rowIcon(icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(url ?? String(localized: "Not set"))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 8)
            if isInUse {
                Text("In use")
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        }
    }
}

#Preview {
    SettingsView()
        .environmentObject(AppData())
}
