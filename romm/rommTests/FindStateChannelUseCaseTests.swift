//
//  FindStateChannelUseCaseTests.swift
//  rommTests
//

import Foundation
import Testing
@testable import romm

private func makeRomFile(id: Int, fileName: String, category: RomFileCategory? = .game) -> RomFileSchema {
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

private func makeDetailedRom(id: Int, files: [RomFileSchema]) -> DetailedRomSchema {
    DetailedRomSchema(
        id: id, igdbId: nil, sgdbId: nil, mobyId: nil, ssId: nil, raId: nil, launchboxId: nil,
        hasheousId: nil, tgdbId: nil, platformId: 1, platformSlug: "snes", platformFsSlug: "snes",
        platformName: "Super Nintendo", platformCustomName: nil, platformDisplayName: "Super Nintendo",
        fsName: files.first?.fileName ?? "", fsNameNoTags: "", fsNameNoExt: "", fsExtension: "",
        fsPath: "", fsSizeBytes: 0, name: "Test Game", slug: "test-game", summary: nil,
        alternativeNames: [], youtubeVideoId: nil,
        metadatum: RomMetadataSchema(
            romId: id, genres: [], franchises: [], collections: [], companies: [],
            gameModes: [], ageRatings: [], firstReleaseDate: nil, averageRating: nil
        ),
        igdbMetadata: nil, mobyMetadata: nil, ssMetadata: nil, launchboxMetadata: nil, hasheousMetadata: nil,
        pathCoverSmall: nil, pathCoverLarge: nil, urlCover: nil, hasManual: false, pathManual: nil,
        urlManual: nil, isUnidentified: false, isIdentified: true, revision: nil, regions: [],
        languages: [], tags: [], crcHash: nil, md5Hash: nil, sha1Hash: nil, multi: nil, files: files,
        fullPath: "", createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0),
        missingFromFs: false, siblings: [],
        romUser: RomUserSchema(
            id: 1, userId: 1, romId: id, createdAt: Date(timeIntervalSince1970: 0),
            updatedAt: Date(timeIntervalSince1970: 0), lastPlayed: nil, noteRawMarkdown: nil,
            noteIsPublic: nil, isMainSibling: nil, backlogged: false, nowPlaying: false, hidden: false,
            rating: 0, difficulty: 0, completion: 0, status: nil, userUsername: "user1"
        ),
        mergedRaMetadata: nil, mergedScreenshots: [], userSaves: [], userStates: [], userScreenshots: [],
        userNotes: nil, userCollections: []
    )
}

private func makeChannel(id: String, label: String, isOwn: Bool, romFileId: Int?) -> ChannelSchema {
    ChannelSchema(id: id, label: label, isOwn: isOwn, romFileId: romFileId, currentSnapshotId: nil, current: nil)
}

/// A `PRommAPIClient` whose only stubbed call is `getRomDetails`; everything
/// else traps via `StubRommAPIClient`.
private final class RomDetailsStubClient: StubRommAPIClient, @unchecked Sendable {
    var detailsToReturn: DetailedRomSchema
    init(detailsToReturn: DetailedRomSchema) { self.detailsToReturn = detailsToReturn }
    override func getRomDetails(id: Int) async throws -> DetailedRomSchema { detailsToReturn }
}

private final class FakeSnapshotsRepository: PSnapshotsRepository, @unchecked Sendable {
    var channelsToReturn: [ChannelSchema] = []
    var error: Error?
    private(set) var requestedRomFileIds: [[Int]] = []

    func listChannels(romFileIds: [Int], deviceId: String?) async throws -> [ChannelSchema] {
        requestedRomFileIds.append(romFileIds)
        if let error { throw error }
        return channelsToReturn
    }

    func push(manifest: SnapshotManifest, parts: [SnapshotStatePart], deviceId: String?) async throws -> SnapshotPushResult {
        fatalError("not used in these tests")
    }
}

@MainActor
struct FindStateChannelUseCaseTests {

    @Test func resolvesTheSyncFileAndItsExistingChannel() async throws {
        let files = [makeRomFile(id: 1, fileName: "game.sfc")]
        let apiClient = RomDetailsStubClient(detailsToReturn: makeDetailedRom(id: 7, files: files))
        let channel = makeChannel(id: "chan-1", label: "battery", isOwn: true, romFileId: 1)
        let repository = FakeSnapshotsRepository()
        repository.channelsToReturn = [channel]
        let useCase = FindStateChannelUseCase(apiClient: apiClient, snapshotsRepository: repository)

        let target = try await useCase.execute(romId: 7, deviceId: "device-1")

        #expect(target.romFileId == 1)
        #expect(target.channel?.id == "chan-1")
        #expect(repository.requestedRomFileIds == [[1]])
    }

    @Test func fallsBackToTheSyncFileIdWhenNoChannelExistsYet() async throws {
        let files = [makeRomFile(id: 1, fileName: "game.sfc")]
        let apiClient = RomDetailsStubClient(detailsToReturn: makeDetailedRom(id: 7, files: files))
        let repository = FakeSnapshotsRepository()
        repository.channelsToReturn = []
        let useCase = FindStateChannelUseCase(apiClient: apiClient, snapshotsRepository: repository)

        let target = try await useCase.execute(romId: 7, deviceId: nil)

        #expect(target.romFileId == 1)
        #expect(target.channel == nil)
    }

    @Test func picksTheCueFileAmongMultipleGameFiles() async throws {
        let files = [
            makeRomFile(id: 1, fileName: "game.bin"),
            makeRomFile(id: 2, fileName: "game.cue")
        ]
        let apiClient = RomDetailsStubClient(detailsToReturn: makeDetailedRom(id: 7, files: files))
        let repository = FakeSnapshotsRepository()
        let useCase = FindStateChannelUseCase(apiClient: apiClient, snapshotsRepository: repository)

        let target = try await useCase.execute(romId: 7, deviceId: nil)

        #expect(target.romFileId == 2)
        #expect(repository.requestedRomFileIds == [[1, 2]])
    }

    @Test func throwsWhenTheRomHasNoGameFile() async throws {
        let files = [makeRomFile(id: 1, fileName: "manual.pdf", category: .manual)]
        let apiClient = RomDetailsStubClient(detailsToReturn: makeDetailedRom(id: 7, files: files))
        let repository = FakeSnapshotsRepository()
        let useCase = FindStateChannelUseCase(apiClient: apiClient, snapshotsRepository: repository)

        await #expect(throws: SnapshotSyncError.noSyncFile(romId: 7)) {
            _ = try await useCase.execute(romId: 7, deviceId: nil)
        }
    }

    @Test func preferredTheChannelMatchingTheSyncFileOverAForeignFileChannel() async throws {
        let files = [makeRomFile(id: 1, fileName: "game.sfc")]
        let apiClient = RomDetailsStubClient(detailsToReturn: makeDetailedRom(id: 7, files: files))
        let repository = FakeSnapshotsRepository()
        repository.channelsToReturn = [
            makeChannel(id: "other-file", label: "battery", isOwn: true, romFileId: 99),
            makeChannel(id: "sync-file", label: "battery", isOwn: true, romFileId: 1)
        ]
        let useCase = FindStateChannelUseCase(apiClient: apiClient, snapshotsRepository: repository)

        let target = try await useCase.execute(romId: 7, deviceId: nil)

        #expect(target.channel?.id == "sync-file")
        #expect(target.romFileId == 1)
    }
}
