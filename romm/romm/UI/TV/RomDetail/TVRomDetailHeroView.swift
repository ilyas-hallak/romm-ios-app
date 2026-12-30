//
//  TVRomDetailHeroView.swift
//  romm-tv
//
//  The detail screen's hero: cover, title, chips and the Play/Continue/
//  Favourite/"…" action row, side by side above the pill tabs.
//

import SwiftUI

struct TVRomDetailHeroView: View {
    let viewModel: TVRomDetailViewModel
    var isPlayFocused: FocusState<Bool>.Binding
    var isMoreFocused: FocusState<Bool>.Binding
    @Binding var showDeleteConfirmation: Bool

    var body: some View {
        HStack(alignment: .center, spacing: RommSpacing.sectionSpacing) {
            cover

            VStack(alignment: .leading, spacing: RommSpacing.rowSpacing) {
                if let eyebrow {
                    Text(eyebrow)
                        .font(RommTypography.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(RommColors.accentOnBackdrop)
                        .shadow(color: .black.opacity(0.5), radius: 2, y: 1)
                }

                Text(viewModel.rom.name)
                    .font(RommTypography.title)
                    .fixedSize(horizontal: false, vertical: true)

                if let credits {
                    Text(credits)
                        .font(RommTypography.body)
                        .foregroundStyle(.secondary)
                }

                if !chips.isEmpty {
                    HStack(spacing: RommSpacing.tightSpacing) {
                        ForEach(chips, id: \.self) { chip in
                            TVDetailChip(text: chip.text, tint: chip.tint)
                        }
                    }
                }

                actionRow
                    .padding(.top, RommSpacing.tightSpacing)
                    .focusSection()
                    // A long version label would otherwise lead up to Favourite.
                    .defaultFocus(isPlayFocused, true, priority: .userInitiated)

                if viewModel.hasVariantChoice {
                    TVRomVariantPicker(viewModel: viewModel)
                        .focusSection()
                }

                if let downloadFailureMessage = viewModel.downloadFailureMessage {
                    Label(downloadFailureMessage, systemImage: "exclamationmark.triangle")
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                }

                if let errorMessage = viewModel.errorMessage ?? membership.errorMessage {
                    Text(errorMessage)
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var cover: some View {
        TVCoverImage(url: viewModel.rom.detailCoverURL.flatMap(URL.init), cornerRadius: RommRadii.card)
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .frame(width: 280)
            .overlay(alignment: .topTrailing) {
                if viewModel.isDownloaded {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.white, RommColors.success)
                        .padding(10)
                        .accessibilityLabel("On this Apple TV")
                }
            }
    }

    private var eyebrow: String? {
        RomMetadataFormatter.eyebrowLine(
            platformDisplayName: viewModel.details?.platformDisplayName,
            releaseYear: viewModel.rom.releaseYear,
            sizeBytes: viewModel.selectedSizeBytes
        )
    }

    private var credits: String? {
        RomMetadataFormatter.creditsLine(
            developer: viewModel.details?.developer, publisher: viewModel.details?.publisher, releaseYear: nil
        )
    }

    private struct Chip: Hashable {
        let text: String
        let tint: Color
    }

    private var chips: [Chip] {
        var chips: [Chip] = []
        for genre in (viewModel.details?.genre ?? []).prefix(2) {
            chips.append(Chip(text: genre, tint: RommColors.accentOnBackdrop))
        }
        if let ageRating = viewModel.details?.ageRatings.first {
            chips.append(Chip(text: ageRating, tint: RommColors.accentOnBackdrop))
        }
        if let averageRating = viewModel.details?.averageRating {
            chips.append(Chip(text: RomMetadataFormatter.ratingBadgeText(averageRating), tint: RommColors.amber))
        }
        return chips
    }

    private var actionRow: some View {
        HStack(spacing: RommSpacing.contentSpacing) {
            mainButton
            continueButton
            favouriteButton
            if viewModel.hasManual {
                manualButton
            }
            moreButton
            if viewModel.canPlay {
                syncStatusLine
            }
        }
    }

    /// Shown when there is something to offer: deleting a game on this Apple
    /// TV, or collections to put it in. Right next to Favourite so the remote
    /// reaches it without leaving the action row.
    @ViewBuilder
    private var moreButton: some View {
        if !viewModel.actions.isEmpty || !membership.collections.isEmpty || viewModel.streamPlacement == .moreMenu {
            Menu {
                if viewModel.streamPlacement == .moreMenu {
                    streamMenuItem
                }
                if !membership.collections.isEmpty {
                    collectionsMenu
                }
                TVGameActionButtons(
                    actions: viewModel.actions,
                    onToggleFavourite: { viewModel.toggleFavourite() },
                    onRequestDelete: { showDeleteConfirmation = true }
                )
            } label: {
                Self.actionLabel(Image(systemName: "ellipsis"))
            }
            .buttonStyle(.bordered)
            .clipShape(Circle())
            .focused(isMoreFocused)
        }
    }

    private var membership: TVCollectionMembership { viewModel.collectionMembership }

    /// One entry per collection, checked when the game is already in it.
    private var collectionsMenu: some View {
        Menu {
            ForEach(membership.collections) { collection in
                Button {
                    Task { await membership.toggle(collection) }
                } label: {
                    if membership.contains(collection) {
                        Label(collection.name, systemImage: "checkmark")
                    } else {
                        Text(collection.name)
                    }
                }
                .disabled(membership.updatingCollectionId != nil)
            }
        } label: {
            Label("Add to Collection", systemImage: "square.stack")
        }
    }

    /// The screen's main action: stream, or play right away if the ROM is on
    /// this Apple TV, otherwise redownload it first and play once it lands.
    /// Stays one button when Play turns into Stream, so it keeps the focus.
    @ViewBuilder
    private var mainButton: some View {
        if isStreamOnly || viewModel.canPlay || isReadyToDownload {
            Button {
                if isStreamOnly { viewModel.stream() } else { viewModel.play() }
            } label: {
                Self.actionLabel(isStreamOnly ? "Stream" : "Play")
            }
            .buttonStyle(.borderedProminent)
            .tint(RommColors.accent)
            .focused(isPlayFocused)
        } else {
            downloadState
        }
    }

    private var isStreamOnly: Bool { viewModel.streamPlacement == .mainButton }

    private var isReadyToDownload: Bool {
        switch viewModel.downloadStatus {
        case nil, .cancelled, .finished: !viewModel.isMissingFromServer
        case .queued, .downloading, .finalizing, .failed: false
        }
    }

    /// Whichever state a redownload is in reuses the main button's slot.
    @ViewBuilder
    private var downloadState: some View {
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
            EmptyView()
        }
    }

    /// The game also plays here, so this says what happens to its progress.
    private var streamMenuItem: some View {
        Section("Progress from this Apple TV is used when it was synced. Save states are not shared.") {
            Button { viewModel.stream() } label: {
                Label("Stream from Server", systemImage: "play.tv")
            }
        }
    }

    /// Resumes from the newest save state, skipped when none exists or this
    /// device's core cannot load it.
    @ViewBuilder
    private var continueButton: some View {
        if let latestState = viewModel.latestState, latestState.isSelectable {
            Button {
                viewModel.playFromState(latestState)
            } label: {
                Self.dynamicActionLabel("Continue · \(latestState.updatedAt.formatted(date: .abbreviated, time: .omitted))")
            }
            .buttonStyle(.bordered)
        }
    }

    private var favouriteButton: some View {
        Button {
            viewModel.toggleFavourite()
        } label: {
            Self.actionLabel(Image(systemName: viewModel.isFavourite ? "heart.fill" : "heart"))
        }
        .buttonStyle(.bordered)
        .tint(viewModel.isFavourite ? RommColors.coralDark : nil)
        .clipShape(Circle())
        .accessibilityLabel(viewModel.isFavourite ? "Remove from Favourites" : "Add to Favourites")
    }

    private var manualButton: some View {
        Button {
            viewModel.openManual()
        } label: {
            Self.actionLabel(Image(systemName: "book"))
        }
        .buttonStyle(.bordered)
        .clipShape(Circle())
        .accessibilityLabel("Manual")
    }

    private var syncStatusLine: some View {
        TVSaveUploadStatusLabel(
            romId: viewModel.selectedRom.id,
            lastSync: viewModel.getLastSyncUseCase.execute(romId: viewModel.selectedRom.id)
        )
    }

    /// Shared minimum size for the action row's label content, so the
    /// rendered button chrome comes out the same height whether the label is
    /// text or a bare icon.
    private static let actionButtonHeight: CGFloat = 64

    private static func actionLabel(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .frame(minHeight: actionButtonHeight)
            .padding(.horizontal, RommSpacing.rowSpacing)
    }

    private static func dynamicActionLabel(_ title: String) -> some View {
        Text(title)
            .frame(minHeight: actionButtonHeight)
            .padding(.horizontal, RommSpacing.rowSpacing)
    }

    private static func actionLabel(_ icon: Image) -> some View {
        icon.frame(width: actionButtonHeight, height: actionButtonHeight)
    }
}

private struct TVDetailChip: View {
    let text: String
    let tint: Color

    var body: some View {
        Text(text)
            .font(RommTypography.caption)
            .fontWeight(.semibold)
            .foregroundStyle(tint)
            .padding(.horizontal, RommSpacing.rowSpacing)
            .padding(.vertical, RommSpacing.tightSpacing)
            .background(Color.black.opacity(0.35), in: Capsule())
    }
}
