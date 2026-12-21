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
    let dependencies: TVDependencies
    @State private var pendingActionRom: DownloadedROM?
    @State private var pendingDeleteRom: DownloadedROM?
    @State private var detailRom: DownloadedROM?

    private let columns = [GridItem(.adaptive(minimum: 220), spacing: RommSpacing.cardSpacing)]

    init(viewModel: TVDownloadsViewModel, dependencies: TVDependencies) {
        _viewModel = State(wrappedValue: viewModel)
        self.dependencies = dependencies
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
                romName: playback.romName,
                romCoverURL: playback.romCoverURL,
                core: playback.core,
                cloudSync: playback.cloudSync,
                getLastSyncUseCase: viewModel.getLastSyncUseCase,
                sharesStatesWithIPhone: playback.sharesStatesWithIPhone,
                controllerProfilePreference: playback.controllerProfilePreference,
                ps1ResolutionPreference: playback.ps1ResolutionPreference,
                picturePreference: playback.picturePreference,
                rewindPreference: playback.rewindPreference,
                analogSticksPreference: playback.analogSticksPreference,
                rumblePreference: playback.rumblePreference,
                onQuit: { viewModel.endPlayback() }
            )
        }
        .redownloadOverlay(
            isPresented: viewModel.redownloadingROM != nil,
            romName: viewModel.redownloadingROM.map(viewModel.title) ?? "",
            status: viewModel.redownloadStatus,
            failureMessage: viewModel.redownloadFailureMessage,
            onCancel: { viewModel.cancelRedownload() },
            onDismissFailure: { viewModel.dismissRedownloadFailure() }
        )
        .confirmationDialog(
            "Delete \(pendingDeleteRom.map(viewModel.title) ?? "") from this Apple TV?",
            isPresented: Binding(
                get: { pendingDeleteRom != nil },
                set: { if !$0 { pendingDeleteRom = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let rom = pendingDeleteRom { viewModel.delete(rom) }
                pendingDeleteRom = nil
            }
            Button("Cancel", role: .cancel) { pendingDeleteRom = nil }
        }
        .confirmationDialog(
            pendingActionRom.map(viewModel.title) ?? "",
            isPresented: Binding(
                get: { pendingActionRom != nil },
                set: { if !$0 { pendingActionRom = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let rom = pendingActionRom {
                Button(playActionTitle(for: rom)) {
                    viewModel.playOrContinue(rom)
                    pendingActionRom = nil
                }
                Button("Details") {
                    detailRom = rom
                    pendingActionRom = nil
                }
                Button("Delete from this Apple TV", role: .destructive) {
                    pendingDeleteRom = rom
                    pendingActionRom = nil
                }
            }
            Button("Cancel", role: .cancel) { pendingActionRom = nil }
        }
        .navigationDestination(item: $detailRom) { rom in
            TVRomDetailView(
                viewModel: TVRomDetailViewModel(
                    rom: rom.toRom(),
                    getRomDetailsUseCase: dependencies.makeGetRomDetailsUseCase(),
                    getRomVariantsUseCase: dependencies.makeGetRomVariantsUseCase(),
                    downloadQueueManager: dependencies.downloadQueueManager,
                    playbackHandler: dependencies.playbackHandler,
                    gameReadyCoordinator: dependencies.gameReadyCoordinator,
                    toggleRomFavoriteUseCase: dependencies.makeToggleRomFavoriteUseCase(),
                    localROMRepository: dependencies.localROMRepository,
                    favoriteStatusStore: dependencies.favoriteStatusStore,
                    gameDataLoader: dependencies.makeTVGameDataLoader(),
                    getLastSyncUseCase: dependencies.getLastSyncUseCase,
                    collectionMembership: dependencies.makeTVCollectionMembership(romId: rom.id)
                )
            )
        }
    }

    /// "Play", or "Continue · <date>" when a local save state exists, the
    /// same choice the detail screen's hero makes between its two buttons.
    private func playActionTitle(for rom: DownloadedROM) -> String {
        guard let latestState = viewModel.latestLocalState(for: rom) else { return "Play" }
        return "Continue · \(latestState.updatedAt.formatted(date: .abbreviated, time: .omitted))"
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
            VStack(alignment: .leading, spacing: RommSpacing.sectionSpacing) {
                ForEach(viewModel.platformSections) { section in
                    platformSection(section)
                }
            }
        }
    }

    private func platformSection(_ section: TVDownloadsPlatformSection) -> some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 2) {
            TVHomeSectionHeader(title: section.displayName)
            LazyVGrid(columns: columns, spacing: RommSpacing.cardSpacing) {
                ForEach(section.roms) { rom in
                    gridCell(for: rom)
                }
            }
        }
    }

    private func gridCell(for rom: DownloadedROM) -> some View {
        Button {
            pendingActionRom = rom
        } label: {
            TVGameCard(
                title: viewModel.title(for: rom),
                coverURL: rom.urlCover.flatMap(URL.init),
                platformSlug: rom.platformSlug,
                isFavourite: viewModel.isFavourite(rom),
                isOnThisAppleTV: true
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            TVGameActionButtons(
                actions: viewModel.actions(for: rom),
                onToggleFavourite: { viewModel.toggleFavourite(for: rom) },
                onRequestDelete: { pendingDeleteRom = rom }
            )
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
