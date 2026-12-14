//
//  TVHomeView.swift
//  romm-tv
//
//  Continue Playing / Recently Added / Recommended for You / Platforms,
//  mirroring the iPhone Home screen's sections as horizontal shelves and a
//  platform grid sized for a 10-foot UI.
//

import SwiftUI

struct TVHomeView: View {
    @State private var viewModel: TVHomeViewModel
    let continuePlaying: TVContinuePlayingController
    let dependencies: TVDependencies
    @FocusState private var isContinueFocused: Bool

    /// Wide enough for a 2:3 cover to read clearly at focus distance, narrower
    /// than the platform grid's cards so several fit on one shelf.
    private let shelfCardWidth: CGFloat = 300

    init(viewModel: TVHomeViewModel, continuePlaying: TVContinuePlayingController, dependencies: TVDependencies) {
        _viewModel = State(wrappedValue: viewModel)
        self.continuePlaying = continuePlaying
        self.dependencies = dependencies
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RommSpacing.sectionSpacing) {
                if let latest = continuePlaying.entries.first {
                    TVContinuePlayingHero(controller: continuePlaying, entry: latest, isFocused: $isContinueFocused)
                }
                TVContinuePlayingRow(controller: continuePlaying, cardWidth: shelfCardWidth)
                TVHomeRomSection(
                    title: "Recently Added",
                    items: viewModel.recentlyAdded,
                    isLoading: viewModel.isLoadingRecentlyAdded,
                    cardWidth: shelfCardWidth,
                    downloadedRomIds: viewModel.downloadedRomIds,
                    dependencies: dependencies
                )
                TVHomeRomSection(
                    title: "Recommended for You",
                    items: viewModel.recommendations,
                    isLoading: viewModel.isLoadingRecommendations,
                    cardWidth: shelfCardWidth,
                    downloadedRomIds: viewModel.downloadedRomIds,
                    dependencies: dependencies,
                    rom: { $0.rom },
                    caption: { $0.seedRomName.map { "Because you played \($0)" } }
                )
                TVHomePlatformSection(
                    rows: viewModel.platformRows,
                    isLoading: viewModel.isLoadingPlatforms,
                    dependencies: dependencies
                )
            }
            .padding(.horizontal, RommSpacing.screenMarginHorizontal)
            .padding(.vertical, RommSpacing.screenMarginVertical)
        }
        .background(RommColors.background)
        .task { await viewModel.load() }
        .onAppear {
            // A game started from a detail screen or another tab moves to
            // the front, so reload before deciding whether the hero's
            // Continue button gets focus.
            continuePlaying.reload()
            isContinueFocused = continuePlaying.entries.first != nil
        }
    }
}

// MARK: - Section header

struct TVHomeSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(RommTypography.heading)
            .foregroundStyle(.primary)
    }
}

// MARK: - ROM shelf

/// Horizontal shelf of `TVGameCard`s, generic over the item type so it covers
/// both plain ROMs (Recently Added) and ROMs annotated with
/// a caption (Recommended for You) without duplicating the layout.
private struct TVHomeRomSection<Item: Identifiable>: View {
    let title: String
    let items: [Item]
    let isLoading: Bool
    let cardWidth: CGFloat
    let downloadedRomIds: Set<Int>
    let dependencies: TVDependencies
    let rom: (Item) -> Rom
    var caption: ((Item) -> String?)? = nil

    var body: some View {
        if isLoading || !items.isEmpty {
            VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 2) {
                TVHomeSectionHeader(title: title)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: RommSpacing.cardSpacing) {
                        if isLoading {
                            ForEach(0..<5, id: \.self) { _ in
                                TVHomeSkeletonCard(width: cardWidth)
                            }
                        } else {
                            ForEach(items) { item in
                                romCard(for: item)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func romCard(for item: Item) -> some View {
        let currentRom = rom(item)
        NavigationLink {
            TVRomDetailView(
                viewModel: TVRomDetailViewModel(
                    rom: currentRom,
                    getRomDetailsUseCase: dependencies.makeGetRomDetailsUseCase(),
                    downloadQueueManager: dependencies.downloadQueueManager,
                    playbackHandler: dependencies.playbackHandler,
                    gameReadyCoordinator: dependencies.gameReadyCoordinator,
                    toggleRomFavoriteUseCase: dependencies.makeToggleRomFavoriteUseCase(),
                    localROMRepository: dependencies.localROMRepository,
                    favoriteStatusStore: dependencies.favoriteStatusStore,
                    getLastSyncUseCase: dependencies.getLastSyncUseCase
                )
            )
        } label: {
            VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 4) {
                TVGameCard(
                    title: currentRom.name,
                    coverURL: currentRom.listCoverURL.flatMap(URL.init),
                    platformSlug: currentRom.platformSlug,
                    releaseYear: currentRom.releaseYear,
                    rating: currentRom.rating,
                    isFavourite: dependencies.favoriteStatusStore.isFavourite(currentRom.id, serverValue: currentRom.isFavourite),
                    isOnThisAppleTV: downloadedRomIds.contains(currentRom.id)
                )
                if let text = caption?(item) {
                    Text(text)
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(width: cardWidth)
        }
        .buttonStyle(.plain)
    }
}

private extension TVHomeRomSection where Item == Rom {
    init(
        title: String,
        items: [Rom],
        isLoading: Bool,
        cardWidth: CGFloat,
        downloadedRomIds: Set<Int>,
        dependencies: TVDependencies
    ) {
        self.init(
            title: title,
            items: items,
            isLoading: isLoading,
            cardWidth: cardWidth,
            downloadedRomIds: downloadedRomIds,
            dependencies: dependencies,
            rom: { $0 }
        )
    }
}

private struct TVHomeSkeletonCard: View {
    let width: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 4) {
            RoundedRectangle(cornerRadius: RommRadii.card, style: .continuous)
                .fill(Color.gray.opacity(0.2))
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
            RoundedRectangle(cornerRadius: RommRadii.thumbnail, style: .continuous)
                .fill(Color.gray.opacity(0.15))
                .frame(width: width * 0.6, height: 18)
        }
        .frame(width: width)
    }
}

// MARK: - Platforms

private struct TVHomePlatformSection: View {
    let rows: [TVPlatformRow]
    let isLoading: Bool
    let dependencies: TVDependencies

    private let columns = [GridItem(.adaptive(minimum: 260), spacing: RommSpacing.cardSpacing)]

    var body: some View {
        if isLoading || !rows.isEmpty {
            VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 2) {
                TVHomeSectionHeader(title: "Platforms")
                LazyVGrid(columns: columns, spacing: RommSpacing.cardSpacing) {
                    if isLoading {
                        ForEach(0..<6, id: \.self) { _ in
                            TVPlatformCardSkeleton()
                        }
                    } else {
                        ForEach(rows) { row in
                            NavigationLink {
                                TVPlatformLibraryView(
                                    viewModel: TVPlatformLibraryViewModel(
                                        platform: row.platform,
                                        getRomsWithFiltersUseCase: dependencies.makeGetRomsWithFiltersUseCase(),
                                        localROMRepository: dependencies.localROMRepository
                                    ),
                                    dependencies: dependencies
                                )
                            } label: {
                                TVPlatformCard(row: row)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }
}
