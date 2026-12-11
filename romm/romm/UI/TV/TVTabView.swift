//
//  TVTabView.swift
//  romm-tv
//
//  Top tab bar shown once this Apple TV is paired: Home, Downloads, Settings,
//  each its own NavigationStack so pushes on one tab don't affect the others.
//

import SwiftUI

struct TVTabView: View {
    let dependencies: TVDependencies
    let continuePlaying: TVContinuePlayingController
    let onLogOut: () -> Void

    var body: some View {
        TabView {
            Tab("Home", systemImage: "house") {
                NavigationStack {
                    TVHomeView(
                        viewModel: TVHomeViewModel(
                            getPlatformsUseCase: dependencies.makeGetPlatformsUseCase(),
                            getRomsWithFiltersUseCase: dependencies.makeGetRomsWithFiltersUseCase(),
                            getRecommendationsUseCase: dependencies.makeGetRecommendationsUseCase(),
                            platformCores: dependencies.platformCores,
                            localROMRepository: dependencies.localROMRepository
                        ),
                        continuePlaying: continuePlaying,
                        dependencies: dependencies
                    )
                }
            }

            Tab("Downloads", systemImage: "arrow.down.circle") {
                NavigationStack {
                    TVDownloadsView(
                        viewModel: TVDownloadsViewModel(
                            localROMRepository: dependencies.localROMRepository,
                            downloadQueueManager: dependencies.downloadQueueManager,
                            localDeviceManager: dependencies.localDeviceManager,
                            playbackHandler: dependencies.playbackHandler,
                            getLastSyncUseCase: dependencies.getLastSyncUseCase
                        )
                    )
                }
            }

            Tab("Settings", systemImage: "gearshape") {
                NavigationStack {
                    TVSettingsView(
                        accountLabel: accountLabel,
                        faceButtonPreference: dependencies.faceButtonPreference,
                        onLogOut: onLogOut
                    )
                }
            }
        }
        .background(RommColors.background)
    }

    private var accountLabel: String? {
        guard let config = dependencies.setupRepository.getSetupConfiguration() else { return nil }
        return "\(config.username) · \(config.serverURL)"
    }
}
