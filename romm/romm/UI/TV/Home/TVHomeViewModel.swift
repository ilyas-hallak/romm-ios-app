//
//  TVHomeViewModel.swift
//  romm
//
//  Mirrors the iPhone HomeViewModel's sections (Continue Playing, Recently
//  Added, Recommended for You, Platforms), loaded in parallel. Collections
//  are left out on purpose, see the iPhone HomeViewModel for the rationale.
//

import Foundation
import Observation

struct TVPlatformRow: Identifiable, Equatable {
    let platform: Platform
    let hasCore: Bool
    var id: Int { platform.id }
}

@Observable
@MainActor
final class TVHomeViewModel {
    private(set) var continuePlaying: [Rom] = []
    private(set) var recentlyAdded: [Rom] = []
    private(set) var recommendations: [Recommendation] = []
    private(set) var platformRows: [TVPlatformRow] = []
    /// ROM ids already on this Apple TV, so shelves can show the "On this Apple TV" badge.
    private(set) var downloadedRomIds: Set<Int> = []

    private(set) var isLoadingContinuePlaying = true
    private(set) var isLoadingRecentlyAdded = true
    private(set) var isLoadingRecommendations = true
    private(set) var isLoadingPlatforms = true

    private(set) var errorMessage: String?

    private let getPlatformsUseCase: GetPlatformsUseCase
    private let getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase
    private let getRecommendationsUseCase: GetRecommendationsUseCase
    private let platformCores: TVPlatformCores
    private let localROMRepository: PLocalROMRepository

    init(
        getPlatformsUseCase: GetPlatformsUseCase,
        getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase,
        getRecommendationsUseCase: GetRecommendationsUseCase,
        platformCores: TVPlatformCores,
        localROMRepository: PLocalROMRepository
    ) {
        self.getPlatformsUseCase = getPlatformsUseCase
        self.getRomsWithFiltersUseCase = getRomsWithFiltersUseCase
        self.getRecommendationsUseCase = getRecommendationsUseCase
        self.platformCores = platformCores
        self.localROMRepository = localROMRepository
    }

    func load() async {
        isLoadingContinuePlaying = true
        isLoadingRecentlyAdded = true
        isLoadingRecommendations = true
        isLoadingPlatforms = true
        errorMessage = nil

        loadDownloadedRomIds()

        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.fetchContinuePlaying() }
            group.addTask { await self.fetchRecentlyAdded() }
            group.addTask { await self.fetchRecommendations() }
            group.addTask { await self.fetchPlatforms() }
        }
    }

    private func loadDownloadedRomIds() {
        do {
            downloadedRomIds = Set(try localROMRepository.getAllDownloadedROMs().map(\.id))
        } catch {
            downloadedRomIds = []
        }
    }

    private func fetchContinuePlaying() async {
        do {
            let response = try await getRomsWithFiltersUseCase.execute(
                limit: 15,
                orderBy: "last_played",
                orderDir: "desc",
                filters: RomFilters(lastPlayed: true)
            )
            continuePlaying = response.roms
        } catch {
            continuePlaying = []
        }
        isLoadingContinuePlaying = false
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
            platformRows = platforms
                .filter { $0.romCount > 0 }
                .map { TVPlatformRow(platform: $0, hasCore: platformCores.core(forPlatformSlug: $0.slug) != nil) }
                .sorted { $0.hasCore && !$1.hasCore }
        } catch {
            platformRows = []
            errorMessage = error.localizedDescription
        }
        isLoadingPlatforms = false
    }
}
