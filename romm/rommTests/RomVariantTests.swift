//
//  RomVariantTests.swift
//  rommTests
//

import Testing
import Foundation
@testable import romm

@MainActor
struct RomVariantTests {

    @Test func labelsAreTheTagsWhenTheTitleIsTheSame() {
        let labels = RomVariantLabel.labels(forFileNames: [
            "Alone in the Dark (GE) - CD1.chd",
            "Alone in the Dark (GE) - CD2.chd"
        ])
        #expect(labels == ["GE, CD1", "GE, CD2"])
    }

    @Test func labelsAreTheFileNamesWhenTheTitlesDiffer() {
        let labels = RomVariantLabel.labels(forFileNames: ["Mario (USA).gba", "Super Mario (USA).gba"])
        #expect(labels == ["Mario (USA)", "Super Mario (USA)"])
    }

    @Test func labelsKeepTheExtensionWhenNothingElseDiffers() {
        let labels = RomVariantLabel.labels(forFileNames: ["Mario (USA).gba", "Mario (USA).zip"])
        #expect(labels == ["Mario (USA).gba", "Mario (USA).zip"])
    }

    @Test func aFolderNameWithADotKeepsItsLastTag() {
        let labels = RomVariantLabel.labels(forFileNames: ["Game (v1.0)", "Game (v1.1)"])
        #expect(labels == ["v1.0", "v1.1"])
    }

    @Test func listDropsDiscSheetsAndFilesTheCoreCannotLoad() {
        let roms = [
            makeRom(1, "Game.m3u"), makeRom(2, "Game (Disc 10).chd"),
            makeRom(3, "Game (Disc 2).chd"), makeRom(4, "Game.srm")
        ]
        let variants = RomVariant.list(from: roms, playableExtensions: ["chd", "m3u"])
        #expect(variants.map(\.id) == [3, 2])
    }

    @Test func listKeepsADiscSheetWithNothingElseToOffer() {
        let variants = RomVariant.list(from: [makeRom(1, "Game.m3u")], playableExtensions: ["chd", "m3u"])
        #expect(variants.map(\.id) == [1])
    }

    @Test func downloadsWithTheSameNameGetDistinctTitles() {
        let disc1 = makeDownload(1, fileName: "Game (Disc 1).chd")
        let disc2 = makeDownload(2, fileName: "Game (Disc 2).chd")
        #expect(disc2.title(among: [disc1, disc2]) == "Game · Disc 2")
        #expect(disc2.title(among: [disc2]) == "Game")
    }

    private func makeRom(_ id: Int, _ fileName: String) -> Rom {
        Rom(id: id, name: "Game", platformId: 1, isPlayable: true, fileName: fileName, platformSlug: "psx")
    }

    private func makeDownload(_ id: Int, fileName: String) -> DownloadedROM {
        DownloadedROM(
            id: id, name: "Game", platformName: "psx", platformSlug: "psx", downloadedAt: Date(),
            totalSizeBytes: 1, localDirectory: "psx/Game (\(id))",
            files: [DownloadedROMFile(fileName: fileName, fileSizeBytes: 1, md5Hash: nil)], urlCover: nil
        )
    }
}
