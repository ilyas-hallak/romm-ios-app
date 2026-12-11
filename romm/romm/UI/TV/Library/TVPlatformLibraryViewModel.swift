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

    private let getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase
    private let localROMRepository: PLocalROMRepository
    private static let pageSize = 60
    /// Within this many items of the end of the loaded list, the next page starts fetching.
    private static let loadMoreThreshold = 12

    private var offset = 0
    private var hasMoreRoms = true

    init(
        platform: Platform,
        getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase,
        localROMRepository: PLocalROMRepository
    ) {
        self.platform = platform
        self.getRomsWithFiltersUseCase = getRomsWithFiltersUseCase
        self.localROMRepository = localROMRepository
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        offset = 0
        hasMoreRoms = true
        downloadedRomIds = Set((try? localROMRepository.getAllDownloadedROMs().map(\.id)) ?? [])
        do {
            let response = try await fetchPage(offset: 0)
            roms = response.roms
            applyPaginationState(from: response)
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
            let response = try await fetchPage(offset: offset)
            roms += response.roms
            applyPaginationState(from: response)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoadingMore = false
    }

    private func isNearEnd(_ rom: Rom) -> Bool {
        guard let index = roms.firstIndex(where: { $0.id == rom.id }) else { return false }
        return index >= roms.count - Self.loadMoreThreshold
    }

    private func fetchPage(offset: Int) async throws -> PaginatedRomsResponse {
        try await getRomsWithFiltersUseCase.execute(
            platformId: platform.id,
            limit: Self.pageSize,
            offset: offset,
            orderBy: "name",
            orderDir: "asc"
        )
    }

    private func applyPaginationState(from response: PaginatedRomsResponse) {
        offset = response.offset + response.limit
        hasMoreRoms = response.hasMore
    }
}
