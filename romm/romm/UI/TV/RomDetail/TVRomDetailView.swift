//
//  TVRomDetailView.swift
//  romm-tv
//
//  Cover, metadata and the Play action for one ROM, over a blurred
//  full-screen backdrop of the cover itself.
//

import SwiftUI

struct TVRomDetailView: View {
    @State private var viewModel: TVRomDetailViewModel
    @FocusState private var isPlayFocused: Bool
    @State private var showDeleteConfirmation = false
    @State private var isSummaryExpanded = false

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

                ScrollView(.vertical, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: RommSpacing.contentSpacing) {
                        Text(viewModel.rom.name)
                            .font(RommTypography.title)

                        HStack(spacing: RommSpacing.rowSpacing) {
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
                            TVRomSummaryText(summary: summary, isExpanded: $isSummaryExpanded)
                        }

                        TVRomMetadataSection(rom: viewModel.rom, details: viewModel.details)

                        if let errorMessage = viewModel.errorMessage {
                            Text(errorMessage)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }

                        TVStateStrip(viewModel: viewModel)

                        HStack(spacing: RommSpacing.contentSpacing) {
                            playButton
                            favouriteButton
                            if !viewModel.actions.isEmpty {
                                moreMenu
                            }
                        }

                        if let failure = viewModel.downloadFailureMessage {
                            Label(failure, systemImage: "exclamationmark.triangle")
                                .font(RommTypography.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: 900, alignment: .leading)
                        }

                        if viewModel.canPlay {
                            syncStatusLine
                        }

                        TVGameDataSection(viewModel: viewModel)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, RommSpacing.tightSpacing)
                }
                .scrollClipDisabled()

                Spacer()
            }
            .padding(.horizontal, RommSpacing.screenMarginHorizontal)
            .padding(.vertical, RommSpacing.screenMarginVertical)
        }
        .task { await viewModel.load() }
        .task { await viewModel.loadGameData() }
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
                romName: playback.romName,
                romCoverURL: playback.romCoverURL,
                core: playback.core,
                cloudSync: playback.cloudSync,
                getLastSyncUseCase: viewModel.getLastSyncUseCase,
                sharesStatesWithIPhone: playback.sharesStatesWithIPhone,
                controllerProfilePreference: playback.controllerProfilePreference,
                ps1ResolutionPreference: playback.ps1ResolutionPreference,
                rewindPreference: playback.rewindPreference,
                analogSticksPreference: playback.analogSticksPreference,
                rumblePreference: playback.rumblePreference,
                onQuit: { viewModel.endPlayback() }
            )
        }
        .redownloadOverlay(
            isPresented: viewModel.isRedownloading || viewModel.redownloadFailureMessage != nil,
            romName: viewModel.rom.name,
            status: viewModel.redownloadStatus,
            failureMessage: viewModel.redownloadFailureMessage,
            onCancel: { viewModel.cancelRedownload() },
            onDismissFailure: { viewModel.dismissRedownloadFailure() }
        )
        .confirmationDialog(
            "Delete \(viewModel.rom.name) from this Apple TV?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { viewModel.deleteFromThisAppleTV() }
            Button("Cancel", role: .cancel) {}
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

    /// The screen's one action: play right away if the ROM is on this Apple
    /// TV, otherwise redownload it first and play once it lands. Whichever
    /// state that redownload is in reuses the same button slot.
    @ViewBuilder
    private var playButton: some View {
        if viewModel.canPlay {
            Button { viewModel.play() } label: { Self.actionLabel("Play") }
                .buttonStyle(.borderedProminent)
                .tint(RommColors.accent)
                .focused($isPlayFocused)
        } else {
            switch viewModel.downloadStatus {
            case .queued:
                Label("Queued", systemImage: "clock")
                    .frame(minHeight: Self.actionButtonHeight)
            case .downloading(let progress, _):
                if let progress {
                    Label("Downloading \(Int((progress * 100).rounded()))%", systemImage: "arrow.down.circle")
                        .frame(minHeight: Self.actionButtonHeight)
                } else {
                    Label("Downloading…", systemImage: "arrow.down.circle")
                        .frame(minHeight: Self.actionButtonHeight)
                }
            case .finalizing:
                Label("Finishing…", systemImage: "arrow.down.circle")
                    .frame(minHeight: Self.actionButtonHeight)
            // Only once nothing is in flight, so a stale flag never hides progress.
            case _ where viewModel.isMissingFromServer:
                Label("File missing on server", systemImage: "exclamationmark.triangle")
                    .frame(minHeight: Self.actionButtonHeight)
            case .failed:
                Button { viewModel.play() } label: { Self.actionLabel("Try Again") }
                    .buttonStyle(.bordered)
            case nil, .cancelled, .finished:
                Button { viewModel.play() } label: { Self.actionLabel("Play") }
                    .buttonStyle(.borderedProminent)
                    .tint(RommColors.accent)
                    .focused($isPlayFocused)
            }
        }
    }

    private var favouriteButton: some View {
        Button {
            viewModel.toggleFavourite()
        } label: {
            Self.actionLabel(Image(systemName: viewModel.isFavourite ? "heart.fill" : "heart"))
        }
        .buttonStyle(.bordered)
        .tint(viewModel.isFavourite ? RommColors.accent : nil)
        .accessibilityLabel(viewModel.isFavourite ? "Remove from Favourites" : "Add to Favourites")
    }

    private var moreMenu: some View {
        Menu {
            TVGameActionButtons(
                actions: viewModel.actions,
                onToggleFavourite: { viewModel.toggleFavourite() },
                onRequestDelete: { showDeleteConfirmation = true }
            )
        } label: {
            Self.actionLabel(Image(systemName: "ellipsis"))
        }
        .buttonStyle(.bordered)
    }

    /// Shared minimum size for the Play/Heart/More row's label content, so
    /// the rendered button chrome comes out the same height whether the
    /// label is text or a bare icon.
    private static let actionButtonHeight: CGFloat = 64

    private static func actionLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .frame(minHeight: actionButtonHeight)
            .padding(.horizontal, RommSpacing.rowSpacing)
    }

    private static func actionLabel(_ icon: Image) -> some View {
        icon.frame(width: actionButtonHeight, height: actionButtonHeight)
    }
}

/// The expandable summary, its own view so `isFocused` reads this button's
/// focus rather than the whole screen's. The highlight's own padding is
/// offset back out so the text still lines up with the title above it.
private struct TVRomSummaryText: View {
    @Environment(\.isFocused) private var isFocused

    let summary: String
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            isExpanded.toggle()
        } label: {
            Text(summary)
                .font(RommTypography.body)
                .multilineTextAlignment(.leading)
                .lineLimit(isExpanded ? nil : 4)
                .frame(maxWidth: 900, alignment: .leading)
                .padding(.horizontal, RommSpacing.rowSpacing)
                .padding(.vertical, RommSpacing.tightSpacing)
                .background(
                    isFocused ? RommColors.accent.opacity(0.15) : Color.clear,
                    in: RoundedRectangle(cornerRadius: RommRadii.card)
                )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -RommSpacing.rowSpacing)
    }
}
