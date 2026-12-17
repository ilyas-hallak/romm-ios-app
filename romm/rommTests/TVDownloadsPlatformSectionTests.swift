//
//  TVDownloadsPlatformSectionTests.swift
//  rommTests
//
//  Grouping downloaded ROMs by platform and ordering the sections and the
//  games within them by when they were last played.
//

import Testing
import Foundation
@testable import romm

struct TVDownloadsPlatformSectionTests {

    @Test func groupsRomsByPlatformSlug() {
        let roms = [
            rom(id: 1, name: "Chrono Trigger", slug: "snes"),
            rom(id: 2, name: "Super Metroid", slug: "snes"),
            rom(id: 3, name: "Mario Kart", slug: "n64")
        ]

        let sections = TVDownloadsPlatformSection.make(from: roms)

        #expect(sections.count == 2)
        #expect(Set(sections.map(\.platformSlug)) == ["snes", "n64"])
    }

    @Test func platformHeaderUsesTheShortName() {
        let roms = [rom(id: 1, name: "Chrono Trigger", slug: "snes", platformName: "Super Nintendo Entertainment System")]

        let sections = TVDownloadsPlatformSection.make(from: roms)

        #expect(sections.first?.displayName == "SNES")
    }

    @Test func platformHeaderFallsBackToThePlatformNameForAnUnknownSlug() {
        let roms = [rom(id: 1, name: "Some Game", slug: "made-up-slug", platformName: "Some Exotic Console")]

        let sections = TVDownloadsPlatformSection.make(from: roms)

        #expect(sections.first?.displayName == "Some Exotic Console")
    }

    @Test func sectionWithTheMostRecentlyPlayedGameComesFirst() {
        let now = Date()
        let roms = [
            rom(id: 1, name: "Old SNES Game", slug: "snes", lastPlayedAt: now.addingTimeInterval(-1000)),
            rom(id: 2, name: "Recent N64 Game", slug: "n64", lastPlayedAt: now)
        ]

        let sections = TVDownloadsPlatformSection.make(from: roms)

        #expect(sections.map(\.platformSlug) == ["n64", "snes"])
    }

    @Test func platformsWithNoPlayedGameSortAlphabeticallyAfterPlayedOnes() {
        let now = Date()
        let roms = [
            rom(id: 1, name: "Unplayed GBA Game", slug: "gba"),
            rom(id: 2, name: "Unplayed NES Game", slug: "nes"),
            rom(id: 3, name: "Played SNES Game", slug: "snes", lastPlayedAt: now)
        ]

        let sections = TVDownloadsPlatformSection.make(from: roms)

        #expect(sections.map(\.displayName) == ["SNES", "GBA", "NES"])
    }

    @Test func withinAPlatformTheMostRecentlyPlayedGameComesFirstThenByName() {
        let now = Date()
        let roms = [
            rom(id: 1, name: "Zelda", slug: "snes"),
            rom(id: 2, name: "Chrono Trigger", slug: "snes", lastPlayedAt: now),
            rom(id: 3, name: "Earthbound", slug: "snes")
        ]

        let sections = TVDownloadsPlatformSection.make(from: roms)

        #expect(sections.first?.roms.map(\.name) == ["Chrono Trigger", "Earthbound", "Zelda"])
    }

    // MARK: - Helpers

    private func rom(
        id: Int,
        name: String,
        slug: String,
        platformName: String? = nil,
        lastPlayedAt: Date? = nil
    ) -> DownloadedROM {
        DownloadedROM(
            id: id,
            name: name,
            platformName: platformName ?? slug,
            platformSlug: slug,
            downloadedAt: Date(),
            totalSizeBytes: 1_000_000,
            localDirectory: "\(slug)/\(name)",
            files: [DownloadedROMFile(fileName: "\(name).rom", fileSizeBytes: 1_000_000)],
            urlCover: nil,
            lastPlayedAt: lastPlayedAt
        )
    }
}
