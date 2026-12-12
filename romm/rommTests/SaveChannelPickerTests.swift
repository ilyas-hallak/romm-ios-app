//
//  SaveChannelPickerTests.swift
//  rommTests
//

import Foundation
import Testing
@testable import romm

private func makeRomFile(
    id: Int,
    fileName: String,
    category: RomFileCategory? = nil
) -> RomFileSchema {
    RomFileSchema(
        id: id,
        romId: 1,
        fileName: fileName,
        filePath: fileName,
        fileSizeBytes: 0,
        fullPath: fileName,
        createdAt: Date(timeIntervalSince1970: 0),
        updatedAt: Date(timeIntervalSince1970: 0),
        lastModified: nil,
        crcHash: nil,
        md5Hash: nil,
        sha1Hash: nil,
        category: category
    )
}

private func makeChannel(
    id: String,
    label: String,
    isOwn: Bool,
    romFileId: Int?
) -> ChannelSchema {
    ChannelSchema(
        id: id,
        label: label,
        isOwn: isOwn,
        romFileId: romFileId,
        currentSnapshotId: nil,
        current: nil
    )
}

@MainActor
struct SaveChannelPickerTests {

    // MARK: - syncFile

    @Test func picksTheOnlyGameFile() {
        let files = [makeRomFile(id: 1, fileName: "game.sfc", category: .game)]
        #expect(SaveChannelPicker.syncFile(in: files)?.id == 1)
    }

    @Test func prefersACueFileOverOtherExtensionsForMultiFileFormats() {
        let files = [
            makeRomFile(id: 1, fileName: "game.bin", category: .game),
            makeRomFile(id: 2, fileName: "game.cue", category: .game)
        ]
        #expect(SaveChannelPicker.syncFile(in: files)?.id == 2)
    }

    @Test func fallsBackToTheAlphabeticallyFirstFileWithoutAPreferredExtension() {
        let files = [
            makeRomFile(id: 1, fileName: "b.sfc", category: .game),
            makeRomFile(id: 2, fileName: "a.sfc", category: .game)
        ]
        #expect(SaveChannelPicker.syncFile(in: files)?.id == 2)
    }

    @Test func treatsANilCategoryAsAGameFile() {
        let files = [makeRomFile(id: 1, fileName: "game.sfc", category: nil)]
        #expect(SaveChannelPicker.syncFile(in: files)?.id == 1)
    }

    @Test func excludesNonGameCategoriesLikeManualsAndPatches() {
        let files = [
            makeRomFile(id: 1, fileName: "manual.pdf", category: .manual),
            makeRomFile(id: 2, fileName: "patch.ips", category: .patch),
            makeRomFile(id: 3, fileName: "game.sfc", category: .game)
        ]
        #expect(SaveChannelPicker.syncFile(in: files)?.id == 3)
    }

    @Test func returnsNilWhenThereIsNoGameFile() {
        let files = [makeRomFile(id: 1, fileName: "manual.pdf", category: .manual)]
        #expect(SaveChannelPicker.syncFile(in: files) == nil)
    }

    @Test func gameFileIdsExcludesNonGameFiles() {
        let files = [
            makeRomFile(id: 1, fileName: "game.sfc", category: .game),
            makeRomFile(id: 2, fileName: "manual.pdf", category: .manual)
        ]
        #expect(SaveChannelPicker.gameFileIds(in: files) == [1])
    }

    // MARK: - stateChannel

    @Test func picksTheOwnBatteryChannel() {
        let channels = [makeChannel(id: "c1", label: "battery", isOwn: true, romFileId: 1)]
        #expect(SaveChannelPicker.stateChannel(in: channels, syncFileId: 1)?.id == "c1")
    }

    @Test func matchIsCaseInsensitiveOnTheLabel() {
        let channels = [makeChannel(id: "c1", label: "Battery", isOwn: true, romFileId: 1)]
        #expect(SaveChannelPicker.stateChannel(in: channels, syncFileId: 1)?.id == "c1")
    }

    @Test func ignoresChannelsNotOwnedByThisUser() {
        let channels = [
            makeChannel(id: "foreign", label: "battery", isOwn: false, romFileId: 1),
            makeChannel(id: "mine", label: "battery", isOwn: true, romFileId: 1)
        ]
        #expect(SaveChannelPicker.stateChannel(in: channels, syncFileId: 1)?.id == "mine")
    }

    @Test func ignoresChannelsWithAnotherLabel() {
        let channels = [
            makeChannel(id: "web-branch", label: "web-player", isOwn: true, romFileId: 1),
            makeChannel(id: "mine", label: "battery", isOwn: true, romFileId: 1)
        ]
        #expect(SaveChannelPicker.stateChannel(in: channels, syncFileId: 1)?.id == "mine")
    }

    @Test func prefersTheChannelMatchingTheSyncFileId() {
        let channels = [
            makeChannel(id: "other-file", label: "battery", isOwn: true, romFileId: 99),
            makeChannel(id: "sync-file", label: "battery", isOwn: true, romFileId: 1)
        ]
        #expect(SaveChannelPicker.stateChannel(in: channels, syncFileId: 1)?.id == "sync-file")
    }

    @Test func fallsBackToTheFirstOwnBatteryChannelWhenNoneMatchesTheSyncFileId() {
        let channels = [makeChannel(id: "other-file", label: "battery", isOwn: true, romFileId: 99)]
        #expect(SaveChannelPicker.stateChannel(in: channels, syncFileId: 1)?.id == "other-file")
    }

    @Test func returnsNilWhenThereIsNoOwnBatteryChannel() {
        let channels = [makeChannel(id: "foreign", label: "battery", isOwn: false, romFileId: 1)]
        #expect(SaveChannelPicker.stateChannel(in: channels, syncFileId: 1) == nil)
    }
}
