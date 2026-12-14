//
//  TVPlatformCoverStore.swift
//  romm
//
//  A handful of cover URLs per platform, for the platform card's mosaic and
//  the library header's backdrop. Fetched once per platform id and cached
//  for the app session, shared between Home and the Platforms tab, so
//  scrolling through either never re-requests the same platform.
//

import Foundation

@MainActor
final class TVPlatformCoverStore {
    private static let coverCount = 4

    private let getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase
    private var cache: [Int: [String]] = [:]
    private var inFlight: [Int: Task<[String], Never>] = [:]

    init(getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase) {
        self.getRomsWithFiltersUseCase = getRomsWithFiltersUseCase
    }

    func covers(forPlatformId platformId: Int) async -> [String] {
        if let cached = cache[platformId] {
            return cached
        }
        if let pending = inFlight[platformId] {
            return await pending.value
        }

        let task = Task<[String], Never> { [getRomsWithFiltersUseCase] in
            do {
                let response = try await getRomsWithFiltersUseCase.execute(platformId: platformId, limit: Self.coverCount)
                return response.roms.compactMap(\.listCoverURL)
            } catch {
                return []
            }
        }
        inFlight[platformId] = task

        let covers = await task.value
        cache[platformId] = covers
        inFlight[platformId] = nil
        return covers
    }
}
