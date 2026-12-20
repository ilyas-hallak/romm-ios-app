//
//  TVBIOSSettingsView.swift
//  romm-tv
//

import SwiftUI

struct TVBIOSSettingsView: View {
    @StateObject private var viewModel: BIOSSettingsViewModel

    init(useCase: PBIOSSyncUseCase, availability: PLibretroCoreAvailability) {
        let cores: [LibretroCore] = [.pcsxRearmed, .flycast, .genesisPlusGX, .beetlePCEFast]
            .filter(availability.isAvailable)
        _viewModel = StateObject(wrappedValue: BIOSSettingsViewModel(useCase: useCase, cores: cores))
    }

    var body: some View {
        TVSettingsPage(title: "BIOS") {
            // Also covers the first frame before `.task` starts loading, so the
            // page never opens without something to focus.
            if viewModel.sections.isEmpty {
                TVSettingsSection {
                    TVSettingsInfoRow { ProgressView() }
                }
            }

            ForEach(viewModel.sections) { section in
                TVSettingsSection(header: section.core.displayName) {
                    if section.statuses.isEmpty {
                        TVSettingsInfoRow(title: "No BIOS requirements configured.")
                    } else {
                        ForEach(section.statuses) { status in
                            TVBIOSRow(status: status) {
                                Task { await viewModel.download(status, in: section.core) }
                            }
                        }
                    }
                }
            }

            if let errorMessage = viewModel.errorMessage {
                TVSettingsSection {
                    TVSettingsInfoRow(title: errorMessage)
                }
            }
        }
        .task { await viewModel.refresh() }
    }
}

private struct TVBIOSRow: View {
    let status: BIOSFileStatus
    let onDownload: () -> Void

    private var isDownloadable: Bool {
        !status.existsLocally && status.canDownload
    }

    // The whole row is the button, so it takes focus even when there is
    // nothing to download.
    var body: some View {
        Button {
            if isDownloadable { onDownload() }
        } label: {
            HStack(spacing: RommSpacing.rowSpacing) {
                statusIcon
                TVSettingsRowLabel(title: status.requirement.fileName, value: statusText)
            }
        }
        .buttonStyle(TVSettingsRowStyle(role: isDownloadable ? .standard : .info))
    }

    @ViewBuilder private var statusIcon: some View {
        switch (status.existsLocally, status.localHashLooksValid, status.canDownload) {
        case (true, true, _):
            Image(systemName: "checkmark.circle.fill").foregroundStyle(RommColors.success)
        case (true, false, _):
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(RommColors.amber)
        case (false, _, true):
            Image(systemName: "arrow.down.circle").foregroundStyle(RommColors.accent)
        case (false, _, false):
            Image(systemName: "xmark.circle").foregroundStyle(.secondary)
        }
    }

    private var statusText: String {
        switch status.local {
        case .missing:
            switch status.server {
            case .available(_, let size, _, _):
                return "Missing · \(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .binary)) · Download"
            case .missing:
                return "Unavailable on server"
            case .unknown:
                return "Platform not found"
            }
        case .present(_, let size):
            let formatted = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .binary)
            return status.localHashLooksValid ? "\(formatted) · Verified" : "\(formatted) · Unverified"
        }
    }
}
