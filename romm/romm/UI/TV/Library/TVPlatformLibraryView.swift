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

    private let columns = [GridItem(.adaptive(minimum: 220), spacing: 40)]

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
                Text("No ROMs on this platform yet.")
                    .foregroundStyle(.secondary)
                    .padding(.top, 120)
            } else {
                LazyVGrid(columns: columns, spacing: 40) {
                    ForEach(viewModel.roms) { rom in
                        NavigationLink {
                            TVRomDetailView(
                                viewModel: TVRomDetailViewModel(
                                    rom: rom,
                                    getRomDetailsUseCase: dependencies.makeGetRomDetailsUseCase(),
                                    downloadQueueManager: dependencies.downloadQueueManager,
                                    playbackHandler: dependencies.playbackHandler
                                )
                            )
                        } label: {
                            VStack(spacing: 8) {
                                TVCoverImage(url: rom.listCoverURL.flatMap(URL.init))
                                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                                Text(rom.name).font(.caption).lineLimit(1)
                            }
                        }
                        .buttonStyle(.card)
                        .onAppear {
                            Task { await viewModel.loadMoreIfNeeded(currentRom: rom) }
                        }
                    }
                }
                .padding(60)

                if viewModel.isLoadingMore {
                    ProgressView().padding(.vertical, 40)
                }
            }
        }
        .navigationTitle(viewModel.platform.displayName)
        .task { await viewModel.load() }
    }
}
