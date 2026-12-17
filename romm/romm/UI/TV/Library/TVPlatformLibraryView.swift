//
//  TVPlatformLibraryView.swift
//  romm-tv
//
//  Cover grid of every ROM on one platform.
//

import SwiftUI

struct TVPlatformLibraryView: View {
    @State private var viewModel: TVPlatformLibraryViewModel
    let dependencies: TVDependencies
    @State private var headerCovers: [String] = []
    @State private var backgroundCoverURL: String?

    private let columns = [GridItem(.adaptive(minimum: 220), spacing: RommSpacing.cardSpacing)]

    init(viewModel: TVPlatformLibraryViewModel, dependencies: TVDependencies) {
        _viewModel = State(wrappedValue: viewModel)
        self.dependencies = dependencies
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RommSpacing.cardSpacing) {
                header

                if viewModel.showsLetterJumpBar {
                    TVLibraryLetterJumpBar(
                        letters: viewModel.availableJumpLetters,
                        selectedLetter: viewModel.selectedChar,
                        onLetterTapped: { letter in
                            Task { await viewModel.jumpToLetter(letter) }
                        }
                    )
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
                            NavigationLink {
                                TVRomDetailView(
                                    viewModel: TVRomDetailViewModel(
                                        rom: rom,
                                        getRomDetailsUseCase: dependencies.makeGetRomDetailsUseCase(),
                                        downloadQueueManager: dependencies.downloadQueueManager,
                                        playbackHandler: dependencies.playbackHandler,
                                        gameReadyCoordinator: dependencies.gameReadyCoordinator,
                                        toggleRomFavoriteUseCase: dependencies.makeToggleRomFavoriteUseCase(),
                                        localROMRepository: dependencies.localROMRepository,
                                        favoriteStatusStore: dependencies.favoriteStatusStore,
                                        gameDataLoader: dependencies.makeTVGameDataLoader(),
                                        getLastSyncUseCase: dependencies.getLastSyncUseCase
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
        .background(TVFocusedCoverBackdrop(coverURL: backgroundCoverURL))
        .task { await viewModel.load() }
        .task(id: viewModel.platform.id) {
            headerCovers = await dependencies.platformCoverStore.covers(forPlatformId: viewModel.platform.id)
        }
    }

    /// Mosaic backdrop, logo and count, in place of a plain title.
    ///
    /// The mosaic and its dimming sit in `.background()`, with the caption as the primary
    /// content: a Kingfisher image view placed as a `ZStack`/`.overlay()` *base*, with other
    /// content layered after it, left that content invisible; backgrounding it instead does not.
    private var header: some View {
        HStack(alignment: .center, spacing: 24) {
            platformIcon
                .frame(width: 64, height: 64)

            VStack(alignment: .leading, spacing: 6) {
                Text(viewModel.platform.displayName)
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
        .frame(height: 280, alignment: .bottomLeading)
        .background(
            GeometryReader { _ in
                ZStack {
                    TVCoverMosaic(covers: headerCovers)
                    Color.black.opacity(0.55)
                }
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: RommRadii.card, style: .continuous))
    }

    private var countLine: String {
        let games = "\(viewModel.platform.romCount) game\(viewModel.platform.romCount == 1 ? "" : "s")"
        guard !viewModel.downloadedRomIds.isEmpty else { return games }
        return "\(games) \u{00B7} \(viewModel.downloadedRomIds.count) on this Apple TV"
    }

    @ViewBuilder
    private var platformIcon: some View {
        if PlatformIcon.hasIcon(for: viewModel.platform.slug) {
            Image(PlatformIcon.assetName(for: viewModel.platform.slug))
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 40))
                .foregroundStyle(.white.opacity(0.8))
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

    private var emptyStateMessage: String {
        viewModel.filterOptions.isActive
            ? "No ROMs match the current filter."
            : "No ROMs on this platform yet."
    }
}
