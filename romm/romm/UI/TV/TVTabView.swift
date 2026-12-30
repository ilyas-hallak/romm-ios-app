//
//  TVTabView.swift
//  romm-tv
//
//  Top tab bar shown once this Apple TV is paired: Home, Library,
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
                            getCollectionsUseCase: dependencies.makeGetCollectionsUseCase(),
                            collectionsCache: dependencies.collectionsCache,
                            coverURLResolver: dependencies.makeCoverURLResolver(),
                            platformCores: dependencies.platformCores,
                            localROMRepository: dependencies.localROMRepository,
                            platformVisibilityPreference: dependencies.platformVisibilityPreference
                        ),
                        continuePlaying: continuePlaying,
                        dependencies: dependencies,
                        isSelectedTab: selection == .home
                    )
                }
            }

            Tab("Library", systemImage: "square.grid.2x2", value: .library) {
                NavigationStack {
                    TVLibraryView(dependencies: dependencies)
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
            tabSwitcher.onStep = { delta in
                // Coming back to a tab with a pushed screen leaves focus on the
                // hidden tab bar, where Back quits the app. So no tab is left like that.
                guard isAtTabRoot else { return }
                selection = selection.stepped(by: delta)
            }
        }
    }

    /// Whether the selected tab shows its first screen with no dialog on top, which
    /// could push one. Asks UIKit, because no path binding sees destination links.
    private var isAtTabRoot: Bool {
        let root = UIApplication.shared.connectedScenes.lazy
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
            .first
        guard root?.presentedViewController == nil else { return false }
        // Without the tab bar controller nothing tells how deep the tab is, so stay.
        guard let tabBarController = root?.firstDescendant(UITabBarController.self) else { return false }
        // UIKit has crashed inside this animation, so a new one waits for it.
        guard tabBarController.transitionCoordinator == nil else { return false }
        let stack = tabBarController.selectedViewController?.firstDescendant(UINavigationController.self)
        // During a pop the stack already counts one screen less.
        return stack?.transitionCoordinator == nil && (stack?.viewControllers.count ?? 0) <= 1
    }
}

private extension UIViewController {
    /// This controller or the first one below it of the given type.
    func firstDescendant<T: UIViewController>(_ type: T.Type) -> T? {
        (self as? T) ?? children.lazy.compactMap { $0.firstDescendant(type) }.first
    }
}
