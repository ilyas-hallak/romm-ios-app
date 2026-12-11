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
    let dependencies: TVDependencies

    /// Wide enough for a 2:3 cover to read clearly at focus distance, narrower
    /// than the platform grid's cards so several fit on one shelf.
    private let shelfCardWidth: CGFloat = 300

    init(viewModel: TVHomeViewModel, dependencies: TVDependencies) {
        _viewModel = State(wrappedValue: viewModel)
        self.dependencies = dependencies
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RommSpacing.sectionSpacing) {
                TVHomeRomSection(
                    title: "Continue Playing",
                    items: viewModel.continuePlaying,
                    isLoading: viewModel.isLoadingContinuePlaying,
                    cardWidth: shelfCardWidth,
                    downloadedRomIds: viewModel.downloadedRomIds,
                    dependencies: dependencies
                )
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
        .navigationTitle("RomM")
        .task { await viewModel.load() }
    }
}

// MARK: - Section header

private struct TVHomeSectionHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .font(RommTypography.heading)
            .foregroundStyle(.primary)
    }
}

// MARK: - ROM shelf

/// Horizontal shelf of `TVGameCard`s, generic over the item type so it covers
/// both plain ROMs (Continue Playing, Recently Added) and ROMs annotated with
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
                    getLastSyncUseCase: dependencies.getLastSyncUseCase
                )
            )
        } label: {
            VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 4) {
                TVGameCard(
                    title: currentRom.name,
                    coverURL: currentRom.listCoverURL.flatMap(URL.init),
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
        .buttonStyle(.card)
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
                            TVHomePlatformSkeletonCard()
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
                            .buttonStyle(.card)
                        }
                    }
                }
            }
        }
    }
}

private struct TVPlatformCard: View {
    let row: TVPlatformRow

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 4) {
            RoundedRectangle(cornerRadius: RommRadii.card, style: .continuous)
                .fill(Color.gray.opacity(0.2))
                .frame(height: 160)
                .overlay(
                    platformIcon
                        .padding(24)
                )
                .opacity(row.hasCore ? 1 : 0.4)
            Text(row.platform.displayName)
                .font(RommTypography.headline)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var platformIcon: some View {
        if PlatformIcon.hasIcon(for: row.platform.slug) {
            Image(PlatformIcon.assetName(for: row.platform.slug))
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: row.hasCore ? "gamecontroller.fill" : "gamecontroller")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
        }
    }
}

private struct TVHomePlatformSkeletonCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 4) {
            RoundedRectangle(cornerRadius: RommRadii.card, style: .continuous)
                .fill(Color.gray.opacity(0.15))
                .frame(height: 160)
            RoundedRectangle(cornerRadius: RommRadii.thumbnail, style: .continuous)
                .fill(Color.gray.opacity(0.12))
                .frame(width: 120, height: 18)
        }
    }
}
