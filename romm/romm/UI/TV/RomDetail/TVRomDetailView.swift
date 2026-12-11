//
//  TVRomDetailView.swift
//  romm-tv
//
//  Cover, metadata and the Download / Play actions for one ROM.
//

import SwiftUI

struct TVRomDetailView: View {
    @State private var viewModel: TVRomDetailViewModel
    @FocusState private var isPlayFocused: Bool

    init(viewModel: TVRomDetailViewModel) {
        _viewModel = State(wrappedValue: viewModel)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 64) {
            TVCoverImage(url: viewModel.rom.detailCoverURL.flatMap(URL.init))
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .frame(width: 360)

            VStack(alignment: .leading, spacing: 20) {
                Text(viewModel.rom.name)
                    .font(.system(size: 48, weight: .bold))

                HStack(spacing: 16) {
                    if let platformName = viewModel.details?.platformDisplayName {
                        Text(platformName)
                    }
                    if let sizeBytes = viewModel.details?.sizeBytes {
                        Text(ByteCountFormatter.string(fromByteCount: Int64(sizeBytes), countStyle: .file))
                    }
                }
                .font(.title3)
                .foregroundStyle(.secondary)

                if let summary = viewModel.details?.summary, !summary.isEmpty {
                    Text(summary)
                        .font(.body)
                        .lineLimit(6)
                }

                if let errorMessage = viewModel.errorMessage {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                HStack(spacing: 24) {
                    downloadButton
                    if viewModel.canPlay {
                        Button("Play") { viewModel.play() }
                            .buttonStyle(.borderedProminent)
                            .focused($isPlayFocused)
                    }
                }
                .padding(.top, 12)
            }

            Spacer()
        }
        .padding(80)
        .task { await viewModel.load() }
        // The Download button that held focus is gone once the download ends.
        .onChange(of: viewModel.canPlay) { _, canPlay in
            if canPlay { isPlayFocused = true }
        }
        .fullScreenCover(item: $viewModel.activePlayback) { playback in
            TVLibretroPlayerView(
                romFileURL: playback.romFileURL,
                romId: playback.romId,
                core: playback.core,
                cloudSync: playback.cloudSync,
                sharesStatesWithIPhone: playback.sharesStatesWithIPhone,
                onQuit: { viewModel.endPlayback() }
            )
        }
    }

    @ViewBuilder
    private var downloadButton: some View {
        switch viewModel.downloadStatus {
        case nil where viewModel.isDownloaded:
            Label("Downloaded", systemImage: "checkmark.circle")
        case nil, .cancelled, .failed:
            Button("Download") { viewModel.download() }
                .buttonStyle(.bordered)
        case .queued:
            Label("Queued", systemImage: "clock")
        case .downloading(let progress, _):
            if let progress {
                Label("Downloading \(Int((progress * 100).rounded()))%", systemImage: "arrow.down.circle")
            } else {
                Label("Downloading…", systemImage: "arrow.down.circle")
            }
        case .finalizing:
            Label("Finishing…", systemImage: "arrow.down.circle")
        case .finished:
            Label("Downloaded", systemImage: "checkmark.circle")
        }
    }
}
