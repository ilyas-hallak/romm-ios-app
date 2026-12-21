//
//  TVSearchView.swift
//  romm-tv
//
//  The Search tab: the system search field (on-screen keyboard and
//  dictation) over a result grid that shares TVGameCard and the library
//  grid's layout with the rest of the Apple TV app.
//

import SwiftUI

struct TVSearchView: View {
    @State private var viewModel: TVSearchViewModel
    let dependencies: TVDependencies

    @State private var searchText = ""
    @State private var backgroundCoverURL: String?

    private let columns = [GridItem(.adaptive(minimum: 220), spacing: RommSpacing.cardSpacing)]

    init(viewModel: TVSearchViewModel, dependencies: TVDependencies) {
        _viewModel = State(wrappedValue: viewModel)
        self.dependencies = dependencies
    }

    var body: some View {
        content
            .background(TVFocusedCoverBackdrop(coverURL: backgroundCoverURL))
            .navigationTitle("Search")
            .searchable(text: $searchText, prompt: "Search ROMs")
            .onSubmit(of: .search) {
                viewModel.search(query: searchText)
            }
            .onChange(of: searchText) { _, newValue in
                viewModel.scheduleSearch(query: newValue)
            }
            .onDisappear {
                viewModel.cancelAllTasks()
            }
    }

    @ViewBuilder
    private var content: some View {
        if viewModel.isLoading && viewModel.results.isEmpty {
            loadingView
        } else if searchText.isEmpty && viewModel.results.isEmpty {
            emptyStateView
        } else if viewModel.results.isEmpty {
            noResultsView
        } else {
            resultsGrid
        }
    }

    private var loadingView: some View {
        VStack {
            Spacer()
            ProgressView("Searching...")
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var emptyStateView: some View {
        VStack(spacing: RommSpacing.sectionSpacing) {
            VStack(spacing: RommSpacing.sectionSpacing / 2) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 80))
                    .foregroundStyle(.secondary)
                Text("Search your library")
                    .font(RommTypography.heading)
                Text("Use the Siri Remote to find a game by name.")
                    .font(RommTypography.body)
                    .foregroundStyle(.secondary)
            }

            if !viewModel.recentTerms.isEmpty {
                recentSearches
            }
        }
        .padding(.top, 120)
        .frame(maxWidth: .infinity)
    }

    private var recentSearches: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing) {
            Text("Recent searches")
                .font(RommTypography.body)
                .foregroundStyle(.secondary)

            HStack(spacing: RommSpacing.cardSpacing) {
                ForEach(viewModel.recentTerms, id: \.self) { term in
                    Button(term) {
                        searchText = term
                        viewModel.search(query: term)
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
    }

    private var noResultsView: some View {
        VStack(spacing: RommSpacing.sectionSpacing / 2) {
            Image(systemName: viewModel.isOffline ? "wifi.slash" : "exclamationmark.magnifyingglass")
                .font(.system(size: 80))
                .foregroundStyle(.secondary)
            Text(viewModel.isOffline ? "Server not reachable" : "No results")
                .font(RommTypography.heading)
            Text(
                viewModel.isOffline
                    ? "Showing only games already on this Apple TV, and none match \"\(searchText)\"."
                    : "No ROMs found for \"\(searchText)\"."
            )
            .font(RommTypography.body)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .padding(.top, 120)
        .frame(maxWidth: .infinity)
    }

    private var resultsGrid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RommSpacing.cardSpacing) {
                if viewModel.isOffline {
                    Label("Showing results from this Apple TV, the server is not reachable", systemImage: "wifi.slash")
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(columns: columns, spacing: RommSpacing.cardSpacing) {
                    ForEach(viewModel.results) { rom in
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
                                platformSlug: rom.platformSlug,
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
                }
            }
            .padding(.horizontal, RommSpacing.screenMarginHorizontal)
            .padding(.vertical, RommSpacing.screenMarginVertical)
        }
    }
}
