//
//  TVHomeViewModel.swift
//  romm
//
//  Mirrors the iPhone HomeViewModel's server sections (Recently Added,
//  Recommended for You), plus the user's own collections, loaded in
//  parallel. Continue Playing comes from this Apple TV instead, see
//  `TVContinuePlayingController`. Platforms live in the Library tab, so Home
//  doesn't repeat that grid.
//

import Foundation
import Observation

@Observable
@MainActor
final class TVHomeViewModel {
    private(set) var recentlyAdded: [Rom] = []
    private(set) var recommendations: [Recommendation] = []
    private(set) var collections: [TVCollectionRow] = []
    /// ROM ids already on this Apple TV, so shelves can show the "On this Apple TV" badge.
    private(set) var downloadedRomIds: Set<Int> = []

    /// Only true until the first load is done. Home loads again after Back, where
    /// skeletons would drop the focused card.
    private(set) var isLoadingRecentlyAdded = true
    private(set) var isLoadingRecommendations = true

    private let getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase
    private let getRecommendationsUseCase: GetRecommendationsUseCase
    private let getCollectionsUseCase: GetCollectionsUseCase
    private let collectionsCache: PCollectionsCacheRepository
    private let coverURLResolver: CoverURLResolver
    private let platformCores: TVPlatformCores
    private let localROMRepository: PLocalROMRepository
    private let platformVisibilityPreference: PTVPlatformVisibilityPreference

    init(
        getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase,
        getRecommendationsUseCase: GetRecommendationsUseCase,
        getCollectionsUseCase: GetCollectionsUseCase,
        collectionsCache: PCollectionsCacheRepository,
        coverURLResolver: CoverURLResolver,
        platformCores: TVPlatformCores,
        localROMRepository: PLocalROMRepository,
        platformVisibilityPreference: PTVPlatformVisibilityPreference = UserDefaultsTVPlatformVisibilityPreferenceStore()
    ) {
        self.getRomsWithFiltersUseCase = getRomsWithFiltersUseCase
        self.getRecommendationsUseCase = getRecommendationsUseCase
        self.getCollectionsUseCase = getCollectionsUseCase
        self.collectionsCache = collectionsCache
        self.coverURLResolver = coverURLResolver
        self.platformCores = platformCores
        self.localROMRepository = localROMRepository
        self.platformVisibilityPreference = platformVisibilityPreference
    }

    func load() async {
        loadDownloadedRomIds()

        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.fetchRecentlyAdded() }
            group.addTask { await self.fetchRecommendations() }
            group.addTask { await self.fetchCollections() }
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
            // Opening a card cancels the load, the next one finishes it. What is
            // already shown stays either way.
            guard !Task.isCancelled else { return }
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
            guard !Task.isCancelled else { return }
        }
        isLoadingRecommendations = false
    }

    private func fetchCollections() async {
        // Home stays usable without collections, offline it shows the cached ones
        // and the Library tab is the place that reports the error.
        let fetched = try? await getCollectionsUseCase.execute()
        guard fetched != nil || collections.isEmpty else { return }
        collections = TVCollectionRow.rows(
            from: fetched ?? collectionsCache.snapshot()?.collections ?? [],
            downloadedRomIds: downloadedRomIds,
            resolver: coverURLResolver
        )
    }

    private func applyPlatformVisibility(to roms: [Rom]) -> [Rom] {
        guard platformVisibilityPreference.showOnlyPlayablePlatforms else { return roms }
        return roms.filter { platformCores.core(forPlatformSlug: $0.platformSlug) != nil }
    }
}
