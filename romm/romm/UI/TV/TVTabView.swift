//
//  TVTabView.swift
//  romm-tv
//
//  Top tab bar shown once this Apple TV is paired: Home, Platforms,
//  Downloads, Settings, Search, each its own NavigationStack so pushes on
//  one tab don't affect the others. Search carries `role: .search`, so the
//  system pins it to the trailing edge regardless of declaration order.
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
                            getPlatformsUseCase: dependencies.makeGetPlatformsUseCase(),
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
                            getLastSyncUseCase: dependencies.getLastSyncUseCase
                        )
                    )
                }
            }

            Tab("Settings", systemImage: "gearshape", value: .settings) {
                NavigationStack {
                    TVSettingsView(
                        accountLabel: accountLabel,
                        controllerProfilePreference: dependencies.controllerProfilePreference,
                        platformVisibilityPreference: dependencies.platformVisibilityPreference,
                        dependencies: dependencies,
                        onLogOut: onLogOut
                    )
                }
            }

            Tab("Search", systemImage: "magnifyingglass", value: .search, role: .search) {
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
        }
        .background(RommColors.background)
        .onAppear {
            tabSwitcher.onStep = { delta in selection = selection.stepped(by: delta) }
        }
    }

    private var accountLabel: String? {
        guard let config = dependencies.setupRepository.getSetupConfiguration() else { return nil }
        return "\(config.username) · \(config.serverURL)"
    }
}
