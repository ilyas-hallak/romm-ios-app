//
//  TVHomeViewModel.swift
//  romm
//
//  Lists the platforms that have ROMs, flagging the ones a bundled tvOS
//  libretro core supports so the screen can put those first.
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
    private(set) var rows: [TVPlatformRow] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    private let getPlatformsUseCase: GetPlatformsUseCase
    private let platformCores: TVPlatformCores

    init(getPlatformsUseCase: GetPlatformsUseCase, platformCores: TVPlatformCores) {
        self.getPlatformsUseCase = getPlatformsUseCase
        self.platformCores = platformCores
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let platforms = try await getPlatformsUseCase.execute()
            rows = platforms
                .filter { $0.romCount > 0 }
                .map { TVPlatformRow(platform: $0, hasCore: platformCores.core(forPlatformSlug: $0.slug) != nil) }
                .sorted { $0.hasCore && !$1.hasCore }
        } catch {
            rows = []
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}
