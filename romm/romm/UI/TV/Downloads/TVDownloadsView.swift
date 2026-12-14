//
//  TVDownloadsView.swift
//  romm-tv
//
//  Cover grid of everything downloaded to this Apple TV: play directly,
//  watch active downloads, see storage used, and delete.
//

import SwiftUI

struct TVDownloadsView: View {
    @State private var viewModel: TVDownloadsViewModel

    private let columns = [GridItem(.adaptive(minimum: 220), spacing: RommSpacing.cardSpacing)]

    init(viewModel: TVDownloadsViewModel) {
        _viewModel = State(wrappedValue: viewModel)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RommSpacing.sectionSpacing) {
                header

                if !viewModel.activeDownloads.isEmpty {
                    activeDownloadsSection
                }

                content
            }
            .padding(.horizontal, RommSpacing.screenMarginHorizontal)
            .padding(.vertical, RommSpacing.screenMarginVertical)
        }
        .background(RommColors.background)
        .task { await viewModel.load() }
        .fullScreenCover(item: $viewModel.activePlayback, onDismiss: {
            TVPlayerFocusLog.logFocusAfterDismiss(from: "downloads")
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

    private var header: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 4) {
            Text("\(viewModel.totalSizeFormatted) used · \(viewModel.freeSpaceFormatted) free")
                .font(RommTypography.body)
                .foregroundStyle(.secondary)

            Text("Games are stored temporarily. tvOS may remove them when space runs low. Your saves stay safe on your RomM server.")
                .font(RommTypography.caption)
                .foregroundStyle(.secondary)

            if let errorMessage = viewModel.errorMessage {
                Text(errorMessage)
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var activeDownloadsSection: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 2) {
            Text("Downloading")
                .font(RommTypography.headline)

            ForEach(viewModel.activeDownloads) { task in
                activeDownloadRow(task)
            }
        }
    }

    @ViewBuilder
    private func activeDownloadRow(_ task: DownloadTask) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(task.name)
                .font(RommTypography.body)

            switch task.status {
            case .queued:
                Text("Queued")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            case .downloading(let progress, let bytesPerSecond):
                if let progress {
                    ProgressView(value: progress)
                }
                Text(DownloadTask.progressLabel(progress: progress, bytesPerSecond: bytesPerSecond))
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            case .finalizing:
                Text("Finishing…")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            case .finished, .failed, .cancelled:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.isLoading && viewModel.downloadedROMs.isEmpty {
            ProgressView().padding(.top, 120)
        } else if viewModel.downloadedROMs.isEmpty {
            emptyState
        } else {
            LazyVGrid(columns: columns, spacing: RommSpacing.cardSpacing) {
                ForEach(viewModel.downloadedROMs) { rom in
                    gridCell(for: rom)
                }
            }
        }
    }

    private func gridCell(for rom: DownloadedROM) -> some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 4) {
            Button {
                viewModel.play(rom)
            } label: {
                ZStack(alignment: .bottom) {
                    TVGameCard(
                        title: rom.name,
                        coverURL: rom.urlCover.flatMap(URL.init),
                        platformSlug: rom.platformSlug,
                        isOnThisAppleTV: true
                    )

                    if viewModel.isRedownloading(romId: rom.id) {
                        Label("Downloading again…", systemImage: "arrow.down.circle")
                            .font(RommTypography.caption)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                            .padding(.bottom, 8)
                    }
                }
            }
            .buttonStyle(.plain)

            Button(role: .destructive) {
                viewModel.delete(rom)
            } label: {
                Label("Delete", systemImage: "trash")
                    .font(RommTypography.caption)
            }
            .buttonStyle(.card)
        }
    }

    private var emptyState: some View {
        VStack(spacing: RommSpacing.cardSpacing / 2) {
            Image(systemName: "arrow.down.circle")
                .font(.system(size: 60))
                .foregroundStyle(.secondary)
            Text("No Downloads Yet")
                .font(RommTypography.heading)
            Text("Download games from a platform to play them here.")
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 120)
    }
}
