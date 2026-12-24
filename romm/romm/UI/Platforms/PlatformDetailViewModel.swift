//
//  PlatformDetailViewModel.swift
//  romm
//
//  Created by Ilyas Hallak on 07.08.25.
//

import Foundation
import Observation

enum PlatformDetailViewState {
    case loading
    case loaded([Rom])
    case loadingMore([Rom]) // Loading more data while showing current data
    case empty(String)
    case error(String)
}

@Observable
@MainActor
class PlatformDetailViewModel {
    var viewState: PlatformDetailViewState = .loading
    /// Where each letter starts in the full list.
    var charIndex: [String: Int] = [:]
    /// The letter the list was jumped to.
    var selectedChar: String?
    var lastLoadedRoms: [Rom] = [] // Keep last loaded ROMs for smooth transitions
    var viewMode: ViewMode = .smallCard
    
    var hasLoadedRoms: Bool {
        !lastLoadedRoms.isEmpty
    }
    
    func hasDataFor(platformId: Int) -> Bool {
        return currentPlatformId == platformId && hasLoadedRoms
    }
    
    var canLoadMore: Bool {
        hasMoreRoms
    }
    
    private let logger = Logger.viewModel
    private let romsWithFiltersUseCase: GetRomsWithFiltersUseCase
    private let getViewModeUseCase: PGetViewModeUseCase
    private let saveViewModeUseCase: PSaveViewModeUseCase
    private var currentOffset = 0
    private let pageSize = 72
    private var hasMoreRoms = true
    private var currentPlatformId: Int?
    private var searchTerm: String?
    private var filters = RomFilters.empty
    /// Lets an answer that was overtaken by a newer request be told apart.
    private var latestRequest = 0
    var currentOrderBy: String = "name"
    var currentOrderDir: String = "asc"

    init(factory: PDependencyFactory = DefaultDependencyFactory.shared) {
        self.romsWithFiltersUseCase = factory.makeGetRomsWithFiltersUseCase()
        self.getViewModeUseCase = factory.makeGetViewModeUseCase()
        self.saveViewModeUseCase = factory.makeSaveViewModeUseCase()

        // Load saved sort preferences asynchronously
        Task {
            await loadSortPreferences()
        }

        loadViewMode()
    }

    private func loadSortPreferences() async {
        let asyncDefaults = AsyncUserDefaults.shared
        if let orderBy = await asyncDefaults.string(forKey: "selectedSortOrderBy") {
            currentOrderBy = orderBy
        }
        if let orderDir = await asyncDefaults.string(forKey: "selectedSortOrderDir") {
            currentOrderDir = orderDir
        }
    }

    func dismissError() {
        viewState = .empty("")
    }

    private func loadViewMode() {
        viewMode = getViewModeUseCase.execute()
    }

    func updateViewMode(_ newMode: ViewMode) {
        viewMode = newMode
        saveViewModeUseCase.execute(newMode)
    }
    
    func loadRoms(for platformId: Int) async {
        currentPlatformId = platformId
        await reload()
    }

    func refreshRoms() async {
        if let selectedChar {
            await jump(to: selectedChar)
        } else {
            await reload()
        }
    }

    func searchRoms(query: String) async {
        searchTerm = query.isEmpty ? nil : query
        await reload()
    }

    /// The server has no filter for a first letter, so this moves the list to
    /// where the letter starts. `nil` goes back to the top.
    func jump(to char: String?) async {
        guard let char else { return await reload() }
        guard let offset = charIndex[char] else { return }
        selectedChar = char
        await load(from: offset)
    }

    func loadMoreRomsIfNeeded() async {
        guard case .loaded(let roms) = viewState, hasMoreRoms else { return }
        viewState = .loadingMore(roms)
        await load(from: currentOffset, appendingTo: roms)
    }

    private func reload() async {
        selectedChar = nil
        await load(from: 0)
    }

    private func load(from offset: Int, appendingTo existingRoms: [Rom] = []) async {
        guard let currentPlatformId else { return }
        if existingRoms.isEmpty { viewState = .loading }
        latestRequest += 1
        let request = latestRequest

        do {
            let response = try await romsWithFiltersUseCase.execute(
                platformId: currentPlatformId,
                searchTerm: searchTerm,
                limit: pageSize,
                offset: offset,
                orderBy: currentOrderBy,
                orderDir: currentOrderDir,
                filters: filters
            )
            guard request == latestRequest else { return }
            show(response, after: existingRoms)
        } catch {
            guard request == latestRequest else { return }
            logger.error("Failed to load ROMs: \(error)")
            viewState = .error(error.localizedDescription)
        }
    }

    private func show(_ response: PaginatedRomsResponse, after existingRoms: [Rom]) {
        let roms = existingRoms + response.roms
        viewState = roms.isEmpty ? .empty(emptyMessage) : .loaded(roms)
        lastLoadedRoms = roms
        charIndex = response.charIndex
        hasMoreRoms = response.hasMore
        currentOffset = response.offset + response.limit
        prefetchCovers(for: response.roms)
        logger.info("Loaded \(response.roms.count) ROMs, \(roms.count) of \(response.total) shown")
    }

    private var emptyMessage: String {
        if let searchTerm { return "No results for '\(searchTerm)'" }
        if filters.hasActiveFilters { return "No ROMs found matching your filters" }
        return "No ROMs found for this platform"
    }

    func clearError() {
        if case .error = viewState {
            viewState = .loading
        }
    }
    
    func sortRoms(orderBy: String, orderDir: String) async {
        logger.info("Sorting ROMs by \(orderBy) \(orderDir)")

        currentOrderBy = orderBy
        currentOrderDir = orderDir

        // Persist sort settings asynchronously (fire and forget)
        Task.detached {
            let asyncDefaults = AsyncUserDefaults.shared
            await asyncDefaults.set(orderBy, forKey: "selectedSortOrderBy")
            await asyncDefaults.set(orderDir, forKey: "selectedSortOrderDir")
        }

        // Reload data with new sorting
        await reload()
    }
    
    func applyFilters(_ filterStates: FilterStates) async {
        logger.info("Applying filters to ROMs")
        
        filters = RomFilters(
            matched: filterStates.showMatched ? true : nil,
            favourite: filterStates.showFavourites ? true : nil,
            duplicate: filterStates.showDuplicates ? true : nil,
            playable: nil,
            missing: filterStates.showMissing ? true : nil,
            hasRa: filterStates.showRetroAchievements ? true : nil,
            verified: filterStates.showVerified ? true : nil,
            selectedGenre: filterStates.selectedGenre,
            selectedFranchise: filterStates.selectedFranchise,
            selectedCollection: filterStates.selectedCollection,
            selectedCompany: filterStates.selectedCompany,
            selectedAgeRating: filterStates.selectedAgeRating,
            selectedStatus: filterStates.selectedStatus,
            selectedRegion: filterStates.selectedRegion,
            selectedLanguage: filterStates.selectedLanguage
        )
        logger.debug("Filter states converted - hasActiveFilters: \(filters.hasActiveFilters)")
        
        await reload()
    }

    private func prefetchCovers(for roms: [Rom]) {
        let urls = roms.compactMap { $0.listCoverURL }.compactMap { URL(string: $0) }
        KingfisherCacheManager.shared.preloadImages(urls: urls)
    }
}

// MARK: - Mock Data for Development
extension PlatformDetailViewModel {
    func loadMockRoms() {
        let mockRoms = [
            Rom(
                id: 1,
                name: "Super Mario Odyssey",
                slug: "super-mario-odyssey",
                summary: "A 3D platformer",
                platformId: 1,
                urlCover: nil,
                releaseYear: 2017,
                isFavourite: true,
                hasRetroAchievements: false,
                isPlayable: true
            ),
            Rom(
                id: 2,
                name: "The Legend of Zelda: Breath of the Wild",
                slug: "zelda-breath-of-the-wild",
                summary: "An adventure game",
                platformId: 1,
                urlCover: nil,
                releaseYear: 2017,
                isFavourite: false,
                hasRetroAchievements: true,
                isPlayable: true
            ),
            Rom(
                id: 3,
                name: "Mario Kart 8 Deluxe",
                slug: "mario-kart-8-deluxe",
                summary: "A racing game",
                platformId: 1,
                urlCover: nil,
                releaseYear: 2017,
                isFavourite: false,
                hasRetroAchievements: false,
                isPlayable: false
            )
        ]
        viewState = .loaded(mockRoms)
    }
}
