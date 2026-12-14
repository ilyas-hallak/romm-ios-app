//
//  TVPlatformsViewModel.swift
//  romm
//
//  The full platform grid for the Platforms tab: every platform with at
//  least one ROM, platforms with a bundled core first.
//

import Foundation
import Observation

@Observable
@MainActor
final class TVPlatformsViewModel {
    private(set) var rows: [TVPlatformRow] = []
    private(set) var isLoading = true
    private(set) var errorMessage: String?

    private let getPlatformsUseCase: GetPlatformsUseCase
    private let platformCores: TVPlatformCores
    private let platformVisibilityPreference: PTVPlatformVisibilityPreference

    init(
        getPlatformsUseCase: GetPlatformsUseCase,
        platformCores: TVPlatformCores,
        platformVisibilityPreference: PTVPlatformVisibilityPreference = UserDefaultsTVPlatformVisibilityPreferenceStore()
    ) {
        self.getPlatformsUseCase = getPlatformsUseCase
        self.platformCores = platformCores
        self.platformVisibilityPreference = platformVisibilityPreference
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let platforms = try await getPlatformsUseCase.execute()
            rows = TVPlatformRow.visibleRows(
                from: platforms,
                platformCores: platformCores,
                showOnlyPlayable: platformVisibilityPreference.showOnlyPlayablePlatforms
            )
        } catch {
            rows = []
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
