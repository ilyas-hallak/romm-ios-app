//
//  TVTabView.swift
//  romm-tv
//
//  Top tab bar shown once this Apple TV is paired: Home, Platforms,
//  Downloads, Search, Settings, each its own NavigationStack so pushes on
//  one tab don't affect the others. Search is a plain tab, not `role:
//  .search`: that role pins the tab to the trailing edge regardless of
//  declaration order, and `TVSearchView` already brings its own search
//  field via `.searchable`, so the role adds nothing here.
//

import SwiftUI

struct TVTabView: View {
    let dependencies: TVDependencies
    let continuePlaying: TVContinuePlayingController
    let onLogOut: () -> Void

    @State private var selection: TVTabItem = .home
    @State private var tabSwitcher = TVTabSwitchController()

    var body: some View {
        TabView(selection: $selection) {
            Tab("Home", systemImage: "house", value: .home) {
                NavigationStack {
                    TVHomeView(
                        viewModel: TVHomeViewModel(
                            getRomsWithFiltersUseCase: dependencies.makeGetRomsWithFiltersUseCase(),
                            getRecommendationsUseCase: dependencies.makeGetRecommendationsUseCase(),
                            platformCores: dependencies.platformCores,
                            localROMRepository: dependencies.localROMRepository,
                            platformVisibilityPreference: dependencies.platformVisibilityPreference
                        ),
                        continuePlaying: continuePlaying,
                        dependencies: dependencies
                    )
                }
            }

            Tab("Platforms", systemImage: "square.grid.2x2", value: .platforms) {
                NavigationStack {
                    TVPlatformsView(
                        viewModel: TVPlatformsViewModel(
                            getPlatformsUseCase: dependencies.makeGetPlatformsUseCase(),
                            platformCores: dependencies.platformCores,
                            localROMRepository: dependencies.localROMRepository,
                            platformVisibilityPreference: dependencies.platformVisibilityPreference
                        ),
                        dependencies: dependencies
                    )
                }
            }

            Tab("Downloads", systemImage: "arrow.down.circle", value: .downloads) {
                NavigationStack {
                    TVDownloadsView(
                        viewModel: TVDownloadsViewModel(
                            localROMRepository: dependencies.localROMRepository,
                            downloadQueueManager: dependencies.downloadQueueManager,
                            localDeviceManager: dependencies.localDeviceManager,
                            playbackHandler: dependencies.playbackHandler,
                            gameReadyCoordinator: dependencies.gameReadyCoordinator,
                            toggleRomFavoriteUseCase: dependencies.makeToggleRomFavoriteUseCase(),
                            favoriteStatusStore: dependencies.favoriteStatusStore,
                            getLastSyncUseCase: dependencies.getLastSyncUseCase,
                            gameDataLoader: dependencies.makeTVGameDataLoader()
                        ),
                        dependencies: dependencies
                    )
                }
            }

            Tab("Search", systemImage: "magnifyingglass", value: .search) {
                NavigationStack {
                    TVSearchView(
                        viewModel: TVSearchViewModel(
                            searchRomsUseCase: dependencies.makeSearchRomsUseCase(),
                            localROMRepository: dependencies.localROMRepository,
                            platformCores: dependencies.platformCores,
                            platformVisibilityPreference: dependencies.platformVisibilityPreference,
                            recentSearchesStore: dependencies.recentSearchesStore
                        ),
                        dependencies: dependencies
                    )
                }
            }

            Tab("Settings", systemImage: "gearshape", value: .settings) {
                NavigationStack {
                    TVSettingsView(
                        controllerProfilePreference: dependencies.controllerProfilePreference,
                        platformVisibilityPreference: dependencies.platformVisibilityPreference,
                        dependencies: dependencies,
                        onLogOut: onLogOut
                    )
                }
            }
        }
        .background(RommColors.background)
        .onAppear {
            tabSwitcher.onStep = { delta in selection = selection.stepped(by: delta) }
        }
    }
}
