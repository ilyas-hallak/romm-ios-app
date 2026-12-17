//
//  TVPlatformLibraryViewModel.swift
//  romm
//
//  The cover grid for one platform.
//

import Foundation
import Observation

@Observable
@MainActor
final class TVPlatformLibraryViewModel {
    let platform: Platform

    private(set) var roms: [Rom] = []
    private(set) var isLoading = false
    private(set) var isLoadingMore = false
    private(set) var errorMessage: String?
    /// ROM ids already on this Apple TV, so the grid can badge them like the home shelves do.
    private(set) var downloadedRomIds: Set<Int> = []
    private(set) var sortOption: TVLibrarySortOption
    private(set) var filterOptions: TVLibraryFilterOptions
    /// A-Z index mapping each letter to its starting offset in the name-sorted list (not a
    /// count, despite the API's own naming), as reported by the server for the current filter.
    private(set) var charIndex: [String: Int] = [:]
    private(set) var selectedChar: String?
    private(set) var totalRoms = 0

    private let getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase
    private let localROMRepository: PLocalROMRepository
    private let sortFilterPreferenceRepository: PTVLibrarySortFilterPreferenceRepository
    private static let pageSize = 60
    /// Within this many items of the end of the loaded list, the next page starts fetching.
    private static let loadMoreThreshold = 12

    private var offset = 0
    private var hasMoreRoms = true

    /// Roms actually shown in the grid. "On this Apple TV" has no server-side equivalent, so it
    /// filters the already server-sorted and server-paged results instead of its own fetch.
    var visibleRoms: [Rom] {
        guard filterOptions.downloadedOnly else { return roms }
        return roms.filter { downloadedRomIds.contains($0.id) }
    }

    /// Below this count, the A-Z jump bar would have nothing useful to jump between.
    private static let jumpBarMinimumRoms = 40

    var showsLetterJumpBar: Bool {
        sortOption == .nameAscending && !filterOptions.downloadedOnly && totalRoms >= Self.jumpBarMinimumRoms
    }

    var availableJumpLetters: [String] {
        charIndex.keys.sorted()
    }

    init(
        platform: Platform,
        getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase,
        localROMRepository: PLocalROMRepository,
        sortFilterPreferenceRepository: PTVLibrarySortFilterPreferenceRepository = UserDefaultsTVLibrarySortFilterPreferenceStore()
    ) {
        self.platform = platform
        self.getRomsWithFiltersUseCase = getRomsWithFiltersUseCase
        self.localROMRepository = localROMRepository
        self.sortFilterPreferenceRepository = sortFilterPreferenceRepository
        self.sortOption = sortFilterPreferenceRepository.sortOption(forPlatformId: platform.id)
        self.filterOptions = sortFilterPreferenceRepository.filterOptions(forPlatformId: platform.id)
    }

    func load() async {
        downloadedRomIds = Set((try? localROMRepository.getAllDownloadedROMs().map(\.id)) ?? [])
        await reload()
    }

    func updateSort(_ option: TVLibrarySortOption) async {
        guard option != sortOption else { return }
        sortOption = option
        sortFilterPreferenceRepository.setSortOption(option, forPlatformId: platform.id)
        // The jump bar (and its letter) only make sense while sorted by name.
        if option != .nameAscending {
            selectedChar = nil
        }
        await reload()
    }

    func updateFilters(_ options: TVLibraryFilterOptions) async {
        guard options != filterOptions else { return }
        filterOptions = options
        sortFilterPreferenceRepository.setFilterOptions(options, forPlatformId: platform.id)
        // The jump bar hides once this filter is on, so drop a letter the user can't clear anymore.
        if options.downloadedOnly {
            selectedChar = nil
        }
        await reload()
    }

    /// Jumps to the first ROM starting with `letter`, or clears the jump when it is already
    /// selected. The API has no way to filter by a starting character, only an A-Z index that
    /// maps each letter straight to its starting offset in the name-sorted list, so this starts
    /// a fresh fetch there, the "serverseitig per Offset" option from the ticket.
    func jumpToLetter(_ letter: String) async {
        if selectedChar == letter {
            selectedChar = nil
            await reload()
        } else {
            selectedChar = letter
            await reload(startingAtOffset: charIndex[letter] ?? 0)
        }
    }

    private func reload(startingAtOffset startOffset: Int = 0) async {
        isLoading = true
        errorMessage = nil
        offset = startOffset
        hasMoreRoms = true
        roms = []
        do {
            try await loadPagesUntilVisibleGrowsOrExhausted()
        } catch {
            roms = []
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    /// Fetches the next page once `currentRom` is near the end of what is already loaded.
    func loadMoreIfNeeded(currentRom: Rom) async {
        guard hasMoreRoms, !isLoading, !isLoadingMore else { return }
        guard isNearEnd(currentRom) else { return }

        isLoadingMore = true
        do {
            try await loadPagesUntilVisibleGrowsOrExhausted()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoadingMore = false
    }

    /// With the "on this Apple TV" filter active, a loaded page can contain no matches at all,
    /// which would otherwise leave nothing on screen to scroll to and trigger a further load.
    /// So this keeps fetching pages until the visible list grows or the server runs out.
    private func loadPagesUntilVisibleGrowsOrExhausted() async throws {
        let visibleCountBefore = visibleRoms.count
        repeat {
            let response = try await fetchPage(offset: offset)
            roms += response.roms
            applyPaginationState(from: response)
        } while filterOptions.downloadedOnly && hasMoreRoms && visibleRoms.count == visibleCountBefore
    }

    private func isNearEnd(_ rom: Rom) -> Bool {
        let list = visibleRoms
        guard let index = list.firstIndex(where: { $0.id == rom.id }) else { return false }
        return index >= list.count - Self.loadMoreThreshold
    }

    private func fetchPage(offset: Int) async throws -> PaginatedRomsResponse {
        try await getRomsWithFiltersUseCase.execute(
            platformId: platform.id,
            limit: Self.pageSize,
            offset: offset,
            orderBy: sortOption.orderBy,
            orderDir: sortOption.orderDir,
            filters: RomFilters(
                favourite: filterOptions.favouritesOnly ? true : nil,
                lastPlayed: sortOption.requiresLastPlayedFilter ? true : nil
            )
        )
    }

    private func applyPaginationState(from response: PaginatedRomsResponse) {
        offset = response.offset + response.limit
        hasMoreRoms = response.hasMore
        totalRoms = response.total
        charIndex = response.charIndex
    }
}
