//
//  TVSaveUploadStatusLabel.swift
//  romm-tv
//
//  Whether a game's progress is safe on the server. tvOS may clear this
//  app's local files at any time, so a save that only exists here is at risk.
//

import SwiftUI

struct TVSaveUploadStatusLabel: View {
    let romId: Int
    let lastSync: SyncMetadata?
    var showsNeverSynced = false
    @ObservedObject private var settings = CloudSaveSyncSettings.shared

    private var status: SaveUploadStatus {
        SaveUploadStatus(
            isSyncEnabled: settings.isEnabled,
            hasPendingUploads: settings.hasPendingUploads(romId: romId),
            lastSync: lastSync?.date
        )
    }

    var body: some View {
        content.font(RommTypography.caption)
    }

    @ViewBuilder
    private var content: some View {
        switch status {
        case .syncOff:
            Label("Cloud sync is off", systemImage: "icloud.slash")
                .foregroundStyle(RommColors.amber)
        case .notUploaded:
            Label("Not on server yet", systemImage: "exclamationmark.icloud.fill")
                .foregroundStyle(RommColors.amber)
        case .onServer(let date):
            Label("Saved to server", systemImage: "checkmark.circle.fill")
                .foregroundStyle(RommColors.success)
                .help(date.formatted(.relative(presentation: .named)))
        case .neverSynced:
            if showsNeverSynced {
                Label("Not synced yet", systemImage: "icloud.slash")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
