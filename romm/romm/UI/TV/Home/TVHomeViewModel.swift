//
//  TVHomeViewModel.swift
//  romm
//
//  Mirrors the iPhone HomeViewModel's server sections (Recently Added,
//  Recommended for You, Platforms), loaded in parallel. Continue Playing
//  comes from this Apple TV instead, see `TVContinuePlayingController`.
//  Collections are left out on purpose, see the iPhone HomeViewModel for the
//  rationale.
//

import Foundation
import Observation

@Observable
@MainActor
final class TVHomeViewModel {
    private(set) var recentlyAdded: [Rom] = []
    private(set) var recommendations: [Recommendation] = []
    private(set) var platformRows: [TVPlatformRow] = []
    /// ROM ids already on this Apple TV, so shelves can show the "On this Apple TV" badge.
    private(set) var downloadedRomIds: Set<Int> = []
    /// Downloaded ROM count per platform slug, for each platform card's "M on this Apple TV" count.
    private(set) var downloadedCountsBySlug: [String: Int] = [:]

    private(set) var isLoadingRecentlyAdded = true
    private(set) var isLoadingRecommendations = true
    private(set) var isLoadingPlatforms = true

    private(set) var errorMessage: String?

    private let getPlatformsUseCase: GetPlatformsUseCase
    private let getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase
    private let getRecommendationsUseCase: GetRecommendationsUseCase
    private let platformCores: TVPlatformCores
    private let localROMRepository: PLocalROMRepository
    private let platformVisibilityPreference: PTVPlatformVisibilityPreference

    init(
        getPlatformsUseCase: GetPlatformsUseCase,
        getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase,
        getRecommendationsUseCase: GetRecommendationsUseCase,
        platformCores: TVPlatformCores,
        localROMRepository: PLocalROMRepository,
        platformVisibilityPreference: PTVPlatformVisibilityPreference = UserDefaultsTVPlatformVisibilityPreferenceStore()
    ) {
        self.getPlatformsUseCase = getPlatformsUseCase
        self.getRomsWithFiltersUseCase = getRomsWithFiltersUseCase
        self.getRecommendationsUseCase = getRecommendationsUseCase
        self.platformCores = platformCores
        self.localROMRepository = localROMRepository
        self.platformVisibilityPreference = platformVisibilityPreference
    }

    func load() async {
        isLoadingRecentlyAdded = true
        isLoadingRecommendations = true
        isLoadingPlatforms = true
        errorMessage = nil

        loadDownloadedRomIds()

        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.fetchRecentlyAdded() }
            group.addTask { await self.fetchRecommendations() }
            group.addTask { await self.fetchPlatforms() }
        }
    }

    private func loadDownloadedRomIds() {
        do {
            let downloadedROMs = try localROMRepository.getAllDownloadedROMs()
            downloadedRomIds = Set(downloadedROMs.map(\.id))
            downloadedCountsBySlug = Dictionary(grouping: downloadedROMs, by: \.platformSlug).mapValues(\.count)
        } catch {
            downloadedRomIds = []
            downloadedCountsBySlug = [:]
        }
    }

    private func fetchRecentlyAdded() async {
        do {
            let response = try await getRomsWithFiltersUseCase.execute(
                limit: 15,
                orderBy: "id",
                orderDir: "desc",
                filters: .empty
            )
            recentlyAdded = response.roms
        } catch {
            recentlyAdded = []
        }
        isLoadingRecentlyAdded = false
    }

    private func fetchRecommendations() async {
        do {
            // Older servers don't expose this endpoint yet (404), so the
            // section simply stays hidden instead of surfacing an error.
            recommendations = try await getRecommendationsUseCase.execute()
        } catch {
            recommendations = []
        }
        isLoadingRecommendations = false
    }

    private func fetchPlatforms() async {
        do {
            let platforms = try await getPlatformsUseCase.execute()
            platformRows = TVPlatformRow.visibleRows(
                from: platforms,
                platformCores: platformCores,
                showOnlyPlayable: platformVisibilityPreference.showOnlyPlayablePlatforms,
                downloadedCounts: downloadedCountsBySlug
            )
        } catch {
            platformRows = []
            errorMessage = error.localizedDescription
        }
        isLoadingPlatforms = false
    }
}
