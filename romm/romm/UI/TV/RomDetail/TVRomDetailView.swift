//
//  TVRomDetailView.swift
//  romm-tv
//
//  Cover, metadata and the Download / Play actions for one ROM, over a
//  blurred full-screen backdrop of the cover itself.
//

import SwiftUI

struct TVRomDetailView: View {
    @State private var viewModel: TVRomDetailViewModel
    @FocusState private var isPlayFocused: Bool

    init(viewModel: TVRomDetailViewModel) {
        _viewModel = State(wrappedValue: viewModel)
    }

    var body: some View {
        ZStack {
            backdrop

            HStack(alignment: .top, spacing: 64) {
                TVCoverImage(url: viewModel.rom.detailCoverURL.flatMap(URL.init), cornerRadius: RommRadii.card)
                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                    .frame(width: 360)
                    .overlay(alignment: .topTrailing) {
                        if viewModel.isDownloaded {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(.white, RommColors.success)
                                .padding(10)
                                .accessibilityLabel("On this Apple TV")
                        }
                    }

                VStack(alignment: .leading, spacing: 20) {
                    Text(viewModel.rom.name)
                        .font(RommTypography.title)

                    HStack(spacing: 16) {
                        if let platformName = viewModel.details?.platformDisplayName {
                            Text(platformName)
                        }
                        if let sizeBytes = viewModel.details?.sizeBytes {
                            Text(ByteCountFormatter.string(fromByteCount: Int64(sizeBytes), countStyle: .file))
                        }
                    }
                    .font(RommTypography.body)
                    .foregroundStyle(.secondary)

                    if let summary = viewModel.details?.summary, !summary.isEmpty {
                        Text(summary)
                            .font(RommTypography.body)
                            .lineLimit(10)
                            .frame(maxWidth: 900, alignment: .leading)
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
                                .tint(RommColors.accent)
                                .focused($isPlayFocused)
                        }
                    }
                    .padding(.top, 12)

                    if let failure = viewModel.downloadFailureMessage {
                        Label(failure, systemImage: "exclamationmark.triangle")
                            .font(RommTypography.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: 900, alignment: .leading)
                    }

                    if viewModel.canPlay {
                        syncStatusLine
                    }
                }

                Spacer()
            }
            .padding(.horizontal, RommSpacing.screenMarginHorizontal)
            .padding(.vertical, RommSpacing.screenMarginVertical)
        }
        .task { await viewModel.load() }
        // The Download button that held focus is gone once the download ends.
        .onChange(of: viewModel.canPlay) { _, canPlay in
            if canPlay { isPlayFocused = true }
        }
        // Back only pops this screen while something on it holds focus, so
        // put it back on Play rather than trusting the cover to restore it.
        .fullScreenCover(item: $viewModel.activePlayback, onDismiss: {
            isPlayFocused = true
            TVPlayerFocusLog.logFocusAfterDismiss(from: "detail")
        }) { playback in
            TVLibretroPlayerView(
                romFileURL: playback.romFileURL,
                romId: playback.romId,
                core: playback.core,
                cloudSync: playback.cloudSync,
                getLastSyncUseCase: viewModel.getLastSyncUseCase,
                sharesStatesWithIPhone: playback.sharesStatesWithIPhone,
                controllerProfilePreference: playback.controllerProfilePreference,
                onQuit: { viewModel.endPlayback() }
            )
        }
    }

    private var backdrop: some View {
        TVCoverImage(url: viewModel.rom.detailCoverURL.flatMap(URL.init))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .blur(radius: 50)
            .overlay(RommColors.background.opacity(0.75))
            .ignoresSafeArea()
    }

    @ViewBuilder
    private var syncStatusLine: some View {
        if let lastSync = viewModel.getLastSyncUseCase.execute(romId: viewModel.rom.id) {
            Label("Saved to server", systemImage: "checkmark.circle.fill")
                .font(RommTypography.caption)
                .foregroundStyle(RommColors.success)
                .help(lastSync.date.formatted(.relative(presentation: .named)))
        }
    }

    @ViewBuilder
    private var downloadButton: some View {
        switch viewModel.downloadStatus {
        case nil where viewModel.isDownloaded:
            Label("Downloaded", systemImage: "checkmark.circle")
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
        // Only once nothing is in flight, so a stale flag never hides progress.
        case _ where viewModel.isMissingFromServer:
            Label("File missing on server", systemImage: "exclamationmark.triangle")
        case nil, .cancelled:
            Button("Download") { viewModel.download() }
                .buttonStyle(.borderedProminent)
                .tint(RommColors.accent)
        case .failed:
            Button("Try Again") { viewModel.download() }
                .buttonStyle(.bordered)
        }
    }
}
