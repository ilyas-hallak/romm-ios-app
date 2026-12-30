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

    /// The last answers as they came, because the setting and the downloads that
    /// shape the shelves can change without a new answer.
    private var fetchedRecentlyAdded: [Rom] = []
    private var fetchedRecommendations: [Recommendation] = []
    private var fetchedCollections: [Collection] = []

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
        showRecentlyAdded()
        showRecommendations()
        showCollections()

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
            fetchedRecentlyAdded = response.roms
            showRecentlyAdded()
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
            fetchedRecommendations = try await getRecommendationsUseCase.execute().filter(\.rom.isPlayable)
            showRecommendations()
        } catch {
            guard !Task.isCancelled else { return }
        }
        isLoadingRecommendations = false
    }

    private func fetchCollections() async {
        // Home stays usable without collections, offline it shows the cached ones
        // and the Library tab is the place that reports the error.
        if let fetched = try? await getCollectionsUseCase.execute() {
            fetchedCollections = fetched
        } else if fetchedCollections.isEmpty {
            fetchedCollections = collectionsCache.snapshot()?.collections ?? []
        }
        showCollections()
    }

    private func showRecentlyAdded() {
        recentlyAdded = fetchedRecentlyAdded.filter(isVisible)
    }

    private func showRecommendations() {
        recommendations = fetchedRecommendations.filter { isVisible($0.rom) }
    }

    private func showCollections() {
        collections = TVCollectionRow.rows(
            from: fetchedCollections, downloadedRomIds: downloadedRomIds, resolver: coverURLResolver
        )
    }

    private func isVisible(_ rom: Rom) -> Bool {
        !platformVisibilityPreference.showOnlyPlayablePlatforms
            || platformCores.core(forPlatformSlug: rom.platformSlug) != nil
    }
}
