//
//  TVLibraryGridViewModel.swift
//  romm
//
//  The cover grid for one platform or collection, see `TVLibrarySource`.
//  A collection also works offline from the list cached on its last load
//  and the games already on this Apple TV.
//

import Foundation
import Observation

@Observable
@MainActor
final class TVLibraryGridViewModel {
    let source: TVLibrarySource

    private(set) var roms: [Rom] = []
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var errorMessage: String?
    /// ROM ids already on this Apple TV, so the grid can badge them like the home shelves do.
    private(set) var downloadedRomIds: Set<Int> = []
    /// How many of those belong to this source, for the header's "on this Apple TV" count.
    private(set) var downloadedCountInSource = 0
    /// The grid shows a collection's cached games because the server is not reachable.
    private(set) var isOffline = false
    private(set) var sortOption: TVLibrarySortOption
    private(set) var filterOptions: TVLibraryFilterOptions

    private let getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase
    private let localROMRepository: PLocalROMRepository
    private let sortFilterPreferenceRepository: PTVLibrarySortFilterPreferenceRepository
    private let collectionsCache: PCollectionsCacheRepository?
    private static let pageSize = 60
    /// Within this many items of the end of the loaded list, the next page starts fetching.
    private static let loadMoreThreshold = 12

    private var offset = 0
    private var hasMoreRoms = true
    /// Goes up with every reload. A page that comes back under an older value
    /// belongs to a sort or filter the player has already left.
    private var generation = 0
    /// The grid is pushed under a ROM's detail screen and this view model
    /// outlives that push, so a second `load()` on the way back must not
    /// refetch and reset `roms`: that would empty the grid underneath the
    /// `ScrollView` for a moment and lose the scroll position the player
    /// had before picking a game.
    private var hasLoadedOnce = false

    /// Roms actually shown in the grid. "On this Apple TV" has no server-side equivalent, so it
    /// filters the already server-sorted and server-paged results instead of its own fetch.
    var visibleRoms: [Rom] {
        guard filterOptions.downloadedOnly else { return roms }
        return roms.filter { downloadedRomIds.contains($0.id) }
    }

    init(
        source: TVLibrarySource,
        getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase,
        localROMRepository: PLocalROMRepository,
        sortFilterPreferenceRepository: PTVLibrarySortFilterPreferenceRepository = UserDefaultsTVLibrarySortFilterPreferenceStore(),
        collectionsCache: PCollectionsCacheRepository? = nil
    ) {
        self.source = source
        self.getRomsWithFiltersUseCase = getRomsWithFiltersUseCase
        self.localROMRepository = localROMRepository
        self.sortFilterPreferenceRepository = sortFilterPreferenceRepository
        self.collectionsCache = collectionsCache
        self.sortOption = sortFilterPreferenceRepository.sortOption(forKey: source.preferenceKey)
        self.filterOptions = sortFilterPreferenceRepository.filterOptions(forKey: source.preferenceKey)
    }

    func load() async {
        let downloaded = (try? localROMRepository.getAllDownloadedROMs()) ?? []
        downloadedRomIds = Set(downloaded.map(\.id))
        downloadedCountInSource = switch source {
        case .platform(let platform): downloaded.filter { $0.platformSlug == platform.slug }.count
        case .collection(let row): row.romIds.intersection(downloadedRomIds).count
        }
        guard !hasLoadedOnce else { return }
        hasLoadedOnce = true
        await reload()
    }

    func updateSort(_ option: TVLibrarySortOption) async {
        guard option != sortOption else { return }
        sortOption = option
        sortFilterPreferenceRepository.setSortOption(option, forKey: source.preferenceKey)
        await reload()
    }

    func updateFilters(_ options: TVLibraryFilterOptions) async {
        guard options != filterOptions else { return }
        filterOptions = options
        sortFilterPreferenceRepository.setFilterOptions(options, forKey: source.preferenceKey)
        await reload()
    }

    private func reload() async {
        generation += 1
        let current = generation
        isLoading = true
        isLoadingMore = false
        errorMessage = nil
        offset = 0
        hasMoreRoms = true
        roms = []
        do {
            try await loadPagesUntilVisibleGrowsOrExhausted()
            guard current == generation else { return }
            isOffline = false
        } catch {
            guard current == generation else { return }
            roms = offlineRoms()
            isOffline = !roms.isEmpty
            hasMoreRoms = false
            if !isOffline {
                errorMessage = error.localizedDescription
            }
        }
        isLoading = false
    }

    /// The collection's games as cached on its last load, plus any game of it on this
    /// Apple TV the cache doesn't know yet. Platforms have no offline list.
    private func offlineRoms() -> [Rom] {
        guard case .collection(let row) = source else { return [] }
        let cached = collectionsCache?.roms(forCollectionKey: source.preferenceKey)?.map { $0.toRom() } ?? []
        let cachedIds = Set(cached.map(\.id))
        let downloaded = ((try? localROMRepository.getAllDownloadedROMs()) ?? [])
            .filter { row.romIds.contains($0.id) && !cachedIds.contains($0.id) }
            .map { $0.toRom() }
        return cached + downloaded
    }

    /// Keeps the full, unfiltered list for offline use. A favourites-only list is a subset.
    private func cacheLoadedRoms() {
        guard case .collection = source, !filterOptions.favouritesOnly, let collectionsCache else { return }
        collectionsCache.saveRoms(roms.map(CachedCollectionRom.init), forCollectionKey: source.preferenceKey)
    }

    /// Fetches the next page once `currentRom` is near the end of what is already loaded.
    func loadMoreIfNeeded(currentRom: Rom) async {
        guard hasMoreRoms, !isLoading, !isLoadingMore else { return }
        guard isNearEnd(currentRom) else { return }

        let current = generation
        isLoadingMore = true
        do {
            try await loadPagesUntilVisibleGrowsOrExhausted()
        } catch {
            guard current == generation else { return }
            errorMessage = error.localizedDescription
        }
        guard current == generation else { return }
        isLoadingMore = false
    }

    /// With the "on this Apple TV" filter active, a loaded page can contain no matches at all,
    /// which would otherwise leave nothing on screen to scroll to and trigger a further load.
    /// So this keeps fetching pages until the visible list grows or the server runs out.
    private func loadPagesUntilVisibleGrowsOrExhausted() async throws {
        let current = generation
        let visibleCountBefore = visibleRoms.count
        repeat {
            let response = try await fetchPage(offset: offset)
            guard current == generation else { return }
            roms += response.roms
            applyPaginationState(from: response)
        } while filterOptions.downloadedOnly && hasMoreRoms && visibleRoms.count == visibleCountBefore
        cacheLoadedRoms()
    }

    private func isNearEnd(_ rom: Rom) -> Bool {
        let list = visibleRoms
        guard let index = list.firstIndex(where: { $0.id == rom.id }) else { return false }
        return index >= list.count - Self.loadMoreThreshold
    }

    private func fetchPage(offset: Int) async throws -> PaginatedRomsResponse {
        try await getRomsWithFiltersUseCase.execute(
            platformId: source.platformId,
            limit: Self.pageSize,
            offset: offset,
            orderBy: sortOption.orderBy,
            orderDir: sortOption.orderDir,
            collectionId: source.collectionId,
            // Without `missing: false` meta id grouping can pick an entry whose
            // file is gone as the face of a group and hide the one that plays.
            filters: RomFilters(
                favourite: filterOptions.favouritesOnly ? true : nil,
                missing: false,
                lastPlayed: sortOption.requiresLastPlayedFilter ? true : nil,
                smartCollectionId: source.smartCollectionId
            )
        )
    }

    private func applyPaginationState(from response: PaginatedRomsResponse) {
        offset = response.offset + response.limit
        hasMoreRoms = response.hasMore
    }
}
