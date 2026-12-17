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
        List {
            Section {
                TVSettingsToggleRow(title: "Cloud Save Sync", isOn: $cloudSyncSettings.isEnabled)
            }

            Section {
                NavigationLink {
                    TVImageCacheSettingsView()
                } label: {
                    TVSettingsRowLabel(title: "Image Cache")
                }
            }

            Section {
                TVSettingsRowLabel(title: "Downloads", value: storageNotice)
            } footer: {
                Text("Space used by downloaded ROMs on this Apple TV.")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .background(RommColors.background)
        .onAppear { refreshStorageNotice() }
    }

    private func refreshStorageNotice() {
        let usedBytes = (try? localROMRepository.getTotalDownloadedSize()) ?? 0
        let used = ByteCountFormatter.string(fromByteCount: usedBytes, countStyle: .file)
        storageNotice = "\(used) used · \(localDeviceManager.availableStorageFormatted) free"
    }
}
