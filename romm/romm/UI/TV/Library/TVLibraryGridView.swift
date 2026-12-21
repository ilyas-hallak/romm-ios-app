//
//  TVLibraryGridView.swift
//  romm-tv
//
//  Cover grid of every ROM on one platform or in one collection.
//

import SwiftUI

struct TVLibraryGridView: View {
    @State private var viewModel: TVLibraryGridViewModel
    let dependencies: TVDependencies
    @State private var backgroundCoverURL: String?

    private let columns = [GridItem(.adaptive(minimum: 220), spacing: RommSpacing.cardSpacing)]

    init(viewModel: TVLibraryGridViewModel, dependencies: TVDependencies) {
        _viewModel = State(wrappedValue: viewModel)
        self.dependencies = dependencies
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RommSpacing.cardSpacing) {
                header

                if viewModel.isOffline {
                    Label("Server not reachable, games on this Apple TV still play", systemImage: "wifi.slash")
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                }

                if viewModel.isLoading && viewModel.visibleRoms.isEmpty {
                    ProgressView().padding(.top, 60)
                } else if let errorMessage = viewModel.errorMessage, viewModel.visibleRoms.isEmpty {
                    Text(errorMessage).foregroundStyle(.secondary).padding(.top, 60)
                } else if viewModel.visibleRoms.isEmpty {
                    emptyState
                } else {
                    LazyVGrid(columns: columns, spacing: RommSpacing.cardSpacing) {
                        ForEach(viewModel.visibleRoms) { rom in
                            Group {
                                if viewModel.isOffline && !viewModel.downloadedRomIds.contains(rom.id) {
                                    needsServerCard(rom)
                                } else {
                                    romLink(rom)
                                }
                            }
                            .onAppear {
                                Task { await viewModel.loadMoreIfNeeded(currentRom: rom) }
                            }
                        }
                    }

                    if viewModel.isLoadingMore {
                        ProgressView().padding(.vertical, 40)
                    }
                }
            }
            .padding(.horizontal, RommSpacing.screenMarginHorizontal)
            .padding(.vertical, RommSpacing.screenMarginVertical)
        }
        .background(TVFocusedCoverBackdrop(coverURL: backgroundCoverURL, dimOpacity: 0.9))
        .task { await viewModel.load() }
    }

    private func romLink(_ rom: Rom) -> some View {
        NavigationLink {
            TVRomDetailView(
                viewModel: TVRomDetailViewModel(
                    rom: rom,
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
        } label: {
            TVGameCard(
                title: rom.name,
                coverURL: rom.listCoverURL.flatMap(URL.init),
                releaseYear: rom.releaseYear,
                rating: rom.rating,
                isFavourite: dependencies.favoriteStatusStore.isFavourite(rom.id, serverValue: rom.isFavourite),
                isOnThisAppleTV: viewModel.downloadedRomIds.contains(rom.id)
            ) { focused in
                guard focused, let coverURL = rom.listCoverURL else { return }
                backgroundCoverURL = coverURL
            }
        }
        .buttonStyle(.plain)
    }

    /// A collection game that isn't on this Apple TV, shown offline but not openable.
    /// Still a focusable button, so the grid can scroll past it.
    private func needsServerCard(_ rom: Rom) -> some View {
        Button {} label: {
            TVGameCard(
                title: rom.name,
                coverURL: rom.listCoverURL.flatMap(URL.init),
                releaseYear: rom.releaseYear
            )
            .opacity(0.4)
            .overlay {
                Text("Needs the server")
                    .font(RommTypography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.6), in: Capsule())
            }
        }
        .buttonStyle(.plain)
    }

    /// Logo and count on a calm purple banner, in place of a plain title.
    private var header: some View {
        HStack(alignment: .center, spacing: 24) {
            sourceIcon
                .frame(height: 64)

            VStack(alignment: .leading, spacing: 6) {
                Text(viewModel.source.title)
                    .font(RommTypography.title)
                    .foregroundStyle(.white)
                Text(countLine)
                    .font(RommTypography.body)
                    .foregroundStyle(.white.opacity(0.7))
            }

            Spacer()

            TVLibrarySortFilterControls(
                sortOption: viewModel.sortOption,
                filterOptions: viewModel.filterOptions,
                onSortChanged: { option in
                    Task { await viewModel.updateSort(option) }
                },
                onFilterChanged: { options in
                    Task { await viewModel.updateFilters(options) }
                }
            )
            .foregroundStyle(.white)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .bottomLeading)
        .frame(height: 220, alignment: .bottomLeading)
        .background(RommColors.accent)
        .clipShape(RoundedRectangle(cornerRadius: RommRadii.card, style: .continuous))
    }

    private var countLine: String {
        let games = "\(viewModel.source.romCount) game\(viewModel.source.romCount == 1 ? "" : "s")"
        guard viewModel.downloadedCountInSource > 0 else { return games }
        return "\(games) \u{00B7} \(viewModel.downloadedCountInSource) on this Apple TV"
    }

    @ViewBuilder
    private var sourceIcon: some View {
        switch viewModel.source {
        case .platform(let platform):
            platformIcon(slug: platform.slug)
                .frame(width: 64)
        case .collection(let row):
            collectionCovers(row.coverURLs)
        }
    }

    @ViewBuilder
    private func platformIcon(slug: String) -> some View {
        if PlatformIcon.hasIcon(for: slug) {
            Image(PlatformIcon.assetName(for: slug))
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 40))
                .foregroundStyle(.white.opacity(0.8))
        }
    }

    @ViewBuilder
    private func collectionCovers(_ urls: [URL]) -> some View {
        if urls.isEmpty {
            Image(systemName: "square.stack.fill")
                .font(.system(size: 40))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 64)
        } else {
            HStack(spacing: 6) {
                ForEach(Array(urls.enumerated()), id: \.offset) { _, url in
                    TVCoverImage(url: url, cornerRadius: 4)
                        .aspectRatio(2.0 / 3.0, contentMode: .fit)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: RommSpacing.sectionSpacing / 2) {
            Image(systemName: "gamecontroller")
                .font(.system(size: 60))
                .foregroundStyle(.secondary)
            Text("No ROMs Yet")
                .font(RommTypography.heading)
            Text(emptyStateMessage)
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 120)
    }

    private var emptySourceMessage: String {
        switch viewModel.source {
        case .platform: "No ROMs on this platform yet."
        case .collection: "No ROMs in this collection yet."
        }
    }

    private var emptyStateMessage: String {
        viewModel.filterOptions.isActive
            ? "No ROMs match the current filter."
            : emptySourceMessage
    }
}
