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
        ScrollView {
            VStack(alignment: .leading, spacing: RommSpacing.sectionSpacing) {
                if viewModel.isLoading && viewModel.sections.isEmpty {
                    ProgressView()
                }

                ForEach(viewModel.sections) { section in
                    VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 2) {
                        Text(section.core.displayName)
                            .font(RommTypography.headline)

                        if section.statuses.isEmpty {
                            Text("No BIOS requirements configured.")
                                .font(RommTypography.caption)
                                .foregroundStyle(.secondary)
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
                    Text(errorMessage)
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, RommSpacing.screenMarginHorizontal)
            .padding(.vertical, RommSpacing.screenMarginVertical)
        }
        .background(RommColors.background)
        .navigationTitle("BIOS Files")
        .task { await viewModel.refresh() }
    }
}

private struct TVBIOSRow: View {
    let status: BIOSFileStatus
    let onDownload: () -> Void

    var body: some View {
        HStack(spacing: RommSpacing.cardSpacing / 2) {
            statusIcon

            VStack(alignment: .leading, spacing: 4) {
                Text(status.requirement.fileName)
                    .font(RommTypography.body)
                Text(detailText)
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if !status.existsLocally && status.canDownload {
                Button("Download", action: onDownload)
                    .buttonStyle(.bordered)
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

    private var detailText: String {
        switch status.local {
        case .missing:
            switch status.server {
            case .available(_, let size, _, _):
                return "Missing locally · Server: \(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .binary))"
            case .missing:
                return "Missing locally · File unavailable on the server."
            case .unknown:
                return "Missing locally · Platform not found on the RomM server."
            }
        case .present(_, let size):
            let formatted = ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .binary)
            return status.localHashLooksValid ? "Local \(formatted) · Hash verified" : "Local \(formatted) · Hash unverified"
        }
    }
}
