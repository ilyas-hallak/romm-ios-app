import Foundation
@testable import romm

func makeRomFile(id: Int, fileName: String, category: RomFileCategory? = .game) -> RomFileSchema {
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

func makeDetailedRom(id: Int, fsName: String? = nil, files: [RomFileSchema]) -> DetailedRomSchema {
    DetailedRomSchema(
        id: id, igdbId: nil, sgdbId: nil, mobyId: nil, ssId: nil, raId: nil, launchboxId: nil,
        hasheousId: nil, tgdbId: nil, platformId: 1, platformSlug: "snes", platformFsSlug: "snes",
        platformName: "Super Nintendo", platformCustomName: nil, platformDisplayName: "Super Nintendo",
        fsName: fsName ?? files.first?.fileName ?? "", fsNameNoTags: "", fsNameNoExt: "", fsExtension: "",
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
