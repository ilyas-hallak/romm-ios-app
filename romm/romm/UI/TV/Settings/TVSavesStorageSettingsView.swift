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

    var body: some View {
        TVSettingsPage(title: "Saves & Storage") {
            TVSettingsSection {
                TVSettingsToggleRow(title: "Cloud Save Sync", isOn: $cloudSyncSettings.isEnabled)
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
    }

    private func refreshStorageNotice() {
        let usedBytes = (try? localROMRepository.getTotalDownloadedSize()) ?? 0
        let used = ByteCountFormatter.string(fromByteCount: usedBytes, countStyle: .file)
        storageNotice = "\(used) used · \(localDeviceManager.availableStorageFormatted) free"
    }
}
