//
//  TVPlatformRowTests.swift
//  rommTests
//
//  Covers TVPlatformRow.visibleRows(): the filter and the sort shared by the
//  Home platform shelf and the Platforms tab.
//

import Testing
import Foundation
@testable import romm

struct TVPlatformRowTests {

    private let platforms = [
        Platform(id: 1, name: "Game Boy", slug: "gb", romCount: 12),
        Platform(id: 2, name: "No ROMs Yet", slug: "empty", romCount: 0),
        Platform(id: 3, name: "No Core", slug: "no-core-slug", romCount: 3)
    ]

    private func makePlatformCores() -> TVPlatformCores {
        let availability = FakeRowCoreAvailability()
        availability.availableCores = [.gambatte]
        return TVPlatformCores(availability: availability)
    }

    @Test func showOnlyPlayableHidesPlatformsWithoutACore() {
        let rows = TVPlatformRow.visibleRows(
            from: platforms,
            platformCores: makePlatformCores(),
            showOnlyPlayable: true
        )

        #expect(rows.map(\.platform.id) == [1])
    }

    @Test func showingEverythingSortsPlatformsWithACoreFirst() {
        let rows = TVPlatformRow.visibleRows(
            from: platforms,
            platformCores: makePlatformCores(),
            showOnlyPlayable: false
        )

        #expect(rows.map(\.platform.id) == [1, 3])
        #expect(rows.first?.isPlayable == true)
        #expect(rows.last?.isPlayable == false)
    }

    @Test func emptyPlatformsAreAlwaysFilteredOut() {
        let rows = TVPlatformRow.visibleRows(
            from: platforms,
            platformCores: makePlatformCores(),
            showOnlyPlayable: false
        )

        #expect(!rows.contains { $0.platform.id == 2 })
    }

    @Test func downloadedCountsAreLookedUpBySlug() {
        let rows = TVPlatformRow.visibleRows(
            from: platforms,
            platformCores: makePlatformCores(),
            showOnlyPlayable: false,
            downloadedCounts: ["gb": 3]
        )

        #expect(rows.first { $0.platform.id == 1 }?.downloadedCount == 3)
        #expect(rows.first { $0.platform.id == 3 }?.downloadedCount == 0)
    }
}

private final class FakeRowCoreAvailability: PLibretroCoreAvailability, @unchecked Sendable {
    var availableCores: Set<LibretroCore> = []

    func isAvailable(_ core: LibretroCore) -> Bool { availableCores.contains(core) }
}
