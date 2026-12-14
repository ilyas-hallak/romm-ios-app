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

    private let columns = [GridItem(.adaptive(minimum: 220), spacing: RommSpacing.cardSpacing)]

    init(viewModel: TVPlatformLibraryViewModel, dependencies: TVDependencies) {
        _viewModel = State(wrappedValue: viewModel)
        self.dependencies = dependencies
    }

    var body: some View {
        ScrollView {
            if viewModel.isLoading && viewModel.roms.isEmpty {
                ProgressView().padding(.top, 120)
            } else if let errorMessage = viewModel.errorMessage, viewModel.roms.isEmpty {
                Text(errorMessage).foregroundStyle(.secondary).padding(.top, 120)
            } else if viewModel.roms.isEmpty {
                emptyState
            } else {
                LazyVGrid(columns: columns, spacing: RommSpacing.cardSpacing) {
                    ForEach(viewModel.roms) { rom in
                        NavigationLink {
                            TVRomDetailView(
                                viewModel: TVRomDetailViewModel(
                                    rom: rom,
                                    getRomDetailsUseCase: dependencies.makeGetRomDetailsUseCase(),
                                    downloadQueueManager: dependencies.downloadQueueManager,
                                    playbackHandler: dependencies.playbackHandler,
                                    gameReadyCoordinator: dependencies.gameReadyCoordinator,
                                    getLastSyncUseCase: dependencies.getLastSyncUseCase
                                )
                            )
                        } label: {
                            TVGameCard(
                                title: rom.name,
                                coverURL: rom.listCoverURL.flatMap(URL.init),
                                releaseYear: rom.releaseYear,
                                rating: rom.rating,
                                isFavourite: rom.isFavourite,
                                isOnThisAppleTV: viewModel.downloadedRomIds.contains(rom.id)
                            )
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            Task { await viewModel.loadMoreIfNeeded(currentRom: rom) }
                        }
                    }
                }
                .padding(.horizontal, RommSpacing.screenMarginHorizontal)
                .padding(.vertical, RommSpacing.screenMarginVertical)

                if viewModel.isLoadingMore {
                    ProgressView().padding(.vertical, 40)
                }
            }
        }
        .background(RommColors.background)
        .navigationTitle(viewModel.platform.displayName)
        .task { await viewModel.load() }
    }

    private var emptyState: some View {
        VStack(spacing: RommSpacing.sectionSpacing / 2) {
            Image(systemName: "gamecontroller")
                .font(.system(size: 60))
                .foregroundStyle(.secondary)
            Text("No ROMs Yet")
                .font(RommTypography.heading)
            Text("No ROMs on this platform yet.")
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 120)
    }
}
