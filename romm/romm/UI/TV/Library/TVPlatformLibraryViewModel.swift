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
    private(set) var errorMessage: String?

    private let getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase
    private static let pageSize = 60

    init(platform: Platform, getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase) {
        self.platform = platform
        self.getRomsWithFiltersUseCase = getRomsWithFiltersUseCase
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let response = try await getRomsWithFiltersUseCase.execute(
                platformId: platform.id,
                limit: Self.pageSize,
                orderBy: "name",
                orderDir: "asc"
            )
            roms = response.roms
        } catch {
            roms = []
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
