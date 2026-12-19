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
        List {
            // Also covers the first frame before `.task` starts loading, so the
            // page never opens without something to focus.
            if viewModel.sections.isEmpty {
                TVSettingsInfoRow { ProgressView() }
            }

            ForEach(viewModel.sections) { section in
                Section {
                    if section.statuses.isEmpty {
                        TVSettingsInfoRow {
                            Text("No BIOS requirements configured.")
                                .font(RommTypography.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(section.statuses) { status in
                            TVBIOSRow(status: status) {
                                Task { await viewModel.download(status, in: section.core) }
                            }
                        }
                    }
                } header: {
                    Text(section.core.displayName)
                }
            }

            if let errorMessage = viewModel.errorMessage {
                Section {
                    TVSettingsInfoRow {
                        Text(errorMessage)
                            .font(RommTypography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .background(RommColors.background)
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
