//
//  TVHomeViewModel.swift
//  romm
//
//  Mirrors the iPhone HomeViewModel's server sections (Recently Added,
//  Recommended for You), loaded in parallel. Continue Playing comes from this
//  Apple TV instead, see `TVContinuePlayingController`. Platforms live in
//  their own tab, so Home doesn't repeat that grid. Collections are left out
//  on purpose, see the iPhone HomeViewModel for the rationale.
//

import Foundation
import Observation

@Observable
@MainActor
final class TVHomeViewModel {
    private(set) var recentlyAdded: [Rom] = []
    private(set) var recommendations: [Recommendation] = []
    /// ROM ids already on this Apple TV, so shelves can show the "On this Apple TV" badge.
    private(set) var downloadedRomIds: Set<Int> = []

    private(set) var isLoadingRecentlyAdded = true
    private(set) var isLoadingRecommendations = true

    private let getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase
    private let getRecommendationsUseCase: GetRecommendationsUseCase
    private let platformCores: TVPlatformCores
    private let localROMRepository: PLocalROMRepository
    private let platformVisibilityPreference: PTVPlatformVisibilityPreference

    init(
        getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase,
        getRecommendationsUseCase: GetRecommendationsUseCase,
        platformCores: TVPlatformCores,
        localROMRepository: PLocalROMRepository,
        platformVisibilityPreference: PTVPlatformVisibilityPreference = UserDefaultsTVPlatformVisibilityPreferenceStore()
    ) {
        self.getRomsWithFiltersUseCase = getRomsWithFiltersUseCase
        self.getRecommendationsUseCase = getRecommendationsUseCase
        self.platformCores = platformCores
        self.localROMRepository = localROMRepository
        self.platformVisibilityPreference = platformVisibilityPreference
    }

    func load() async {
        isLoadingRecentlyAdded = true
        isLoadingRecommendations = true

        loadDownloadedRomIds()

        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.fetchRecentlyAdded() }
            group.addTask { await self.fetchRecommendations() }
        }
    }

    private func loadDownloadedRomIds() {
        do {
            downloadedRomIds = Set(try localROMRepository.getAllDownloadedROMs().map(\.id))
        } catch {
            downloadedRomIds = []
        }
    }

    private func fetchRecentlyAdded() async {
        do {
            let response = try await getRomsWithFiltersUseCase.execute(
                limit: 15,
                orderBy: "id",
                orderDir: "desc",
                filters: RomFilters(missing: false)
            )
            recentlyAdded = applyPlatformVisibility(to: response.roms)
        } catch {
            recentlyAdded = []
        }
        isLoadingRecentlyAdded = false
    }

    private func fetchRecommendations() async {
        do {
            // Older servers don't expose this endpoint yet (404), so the
            // section simply stays hidden instead of surfacing an error.
            let fetched = try await getRecommendationsUseCase.execute().filter(\.rom.isPlayable)
            recommendations = platformVisibilityPreference.showOnlyPlayablePlatforms
                ? fetched.filter { platformCores.core(forPlatformSlug: $0.rom.platformSlug) != nil }
                : fetched
        } catch {
            recommendations = []
        }
        isLoadingRecommendations = false
    }

    private func applyPlatformVisibility(to roms: [Rom]) -> [Rom] {
        guard platformVisibilityPreference.showOnlyPlayablePlatforms else { return roms }
        return roms.filter { platformCores.core(forPlatformSlug: $0.platformSlug) != nil }
    }
}
