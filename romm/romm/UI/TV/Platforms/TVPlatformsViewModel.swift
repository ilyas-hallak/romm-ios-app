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
    private let localROMRepository: PLocalROMRepository

    init(
        getPlatformsUseCase: GetPlatformsUseCase,
        platformCores: TVPlatformCores,
        localROMRepository: PLocalROMRepository,
        platformVisibilityPreference: PTVPlatformVisibilityPreference = UserDefaultsTVPlatformVisibilityPreferenceStore()
    ) {
        self.getPlatformsUseCase = getPlatformsUseCase
        self.platformCores = platformCores
        self.localROMRepository = localROMRepository
        self.platformVisibilityPreference = platformVisibilityPreference
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let platforms = try await getPlatformsUseCase.execute()
            rows = visibleRows(from: platforms)
            isLoading = false
            // A slow answer must not hold up what plays here anyway.
            await platformCores.refreshStreaming()
            rows = visibleRows(from: platforms)
        } catch {
            rows = []
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    private func visibleRows(from platforms: [Platform]) -> [TVPlatformRow] {
        TVPlatformRow.visibleRows(
            from: platforms,
            platformCores: platformCores,
            showOnlyPlayable: platformVisibilityPreference.showOnlyPlayablePlatforms,
            downloadedCounts: downloadedCountsBySlug()
        )
    }

    private func downloadedCountsBySlug() -> [String: Int] {
        let downloadedROMs = (try? localROMRepository.getAllDownloadedROMs()) ?? []
        return Dictionary(grouping: downloadedROMs, by: \.platformSlug).mapValues(\.count)
    }
}
