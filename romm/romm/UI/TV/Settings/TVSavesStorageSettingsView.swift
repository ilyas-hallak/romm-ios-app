//
//  TVSavesStorageSettingsView.swift
//  romm-tv
//

import SwiftUI

struct TVSavesStorageSettingsView: View {
    let localROMRepository: PLocalROMRepository
    let localDeviceManager: LocalDeviceManager
    @StateObject private var cloudSyncSettings = CloudSaveSyncSettings.shared
    @State private var storageNotice = "Calculating…"
    @State private var showsSyncOffWarning = false

    var body: some View {
        TVSettingsPage(title: "Saves & Storage") {
            TVSettingsSection(footer: "Apple TV can delete local saves at any time to free up space.") {
                TVSettingsToggleRow(title: "Cloud Save Sync", isOn: syncToggle)
                if cloudSyncSettings.gamesWithPendingUploads > 0 {
                    TVSettingsInfoRow(
                        title: "Games with saves not on the server",
                        value: "\(cloudSyncSettings.gamesWithPendingUploads)"
                    )
                }
            }

            TVSettingsSection(footer: "Space used by downloaded ROMs on this Apple TV.") {
                TVSettingsInfoRow(title: "Downloads", value: storageNotice)
            }

            TVSettingsSection {
                TVSettingsLinkRow(title: "Image Cache") {
                    TVImageCacheSettingsView()
                }
            }
        }
        .onAppear { refreshStorageNotice() }
        .confirmationDialog(
            "Turn off Cloud Save Sync?",
            isPresented: $showsSyncOffWarning,
            titleVisibility: .visible
        ) {
            Button("Turn Off", role: .destructive) { cloudSyncSettings.isEnabled = false }
            Button("Keep On", role: .cancel) {}
        } message: {
            Text("Your saves will only exist on this Apple TV. It can delete them at any time to free up space, and then they are gone for good.")
        }
    }

    /// Turning it on is harmless, turning it off can cost progress.
    private var syncToggle: Binding<Bool> {
        Binding(
            get: { cloudSyncSettings.isEnabled },
            set: { isOn in
                if isOn { cloudSyncSettings.isEnabled = true } else { showsSyncOffWarning = true }
            }
        )
    }

    private func refreshStorageNotice() {
        let usedBytes = (try? localROMRepository.getTotalDownloadedSize()) ?? 0
        let used = ByteCountFormatter.string(fromByteCount: usedBytes, countStyle: .file)
        storageNotice = "\(used) used · \(localDeviceManager.availableStorageFormatted) free"
    }
}
