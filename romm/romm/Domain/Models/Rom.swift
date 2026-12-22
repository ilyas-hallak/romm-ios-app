//
//  Rom.swift
//  romm
//
//  Created by Ilyas Hallak on 06.08.25.
//

import Foundation

struct SiblingRom: Identifiable, Equatable {
    let id: Int
    let name: String?
    let fsNameNoTags: String
    let fsNameNoExt: String
    let sortComparator: String
    
    var displayName: String {
        return name ?? fsNameNoExt
    }
    
    var displayNameWithExtension: String {
        // Use fsNameNoTags as it contains the most specific filename info including disc/cd info
        // If fsNameNoTags is empty, fallback to name or fsNameNoExt
        if !fsNameNoTags.isEmpty {
            return fsNameNoTags
        } else if let name = name, !name.isEmpty {
            return name
        } else {
            return fsNameNoExt
        }
    }
}

struct Rom: Identifiable, Equatable {
    let id: Int
    let name: String
    let slug: String
    let summary: String?
    let platformId: Int
    let urlCover: String?
    /// Cover on the user's own server, 240x360. Already absolute and ready for Kingfisher.
    let coverURLSmall: String?
    /// Cover on the user's own server, 600x900. Already absolute and ready for Kingfisher.
    let coverURLLarge: String?
    let releaseYear: Int?
    let isFavourite: Bool
    let hasRetroAchievements: Bool
    let retroAchievementsGameId: Int?
    let isPlayable: Bool
    /// When this user last played the ROM on the server, independent of any
    /// local "last played" stamp a device keeps for offline sorting.
    let lastPlayed: Date?

    // Additional fields for table display
    let sizeBytes: Int?
    let createdAt: String?
    let rating: Double?
    let languages: [String]
    let regions: [String]
    let fileName: String?
    let platformSlug: String?
    
    // Filter-relevant metadata fields
    let genres: [String]
    let franchises: [String]
    let companies: [String]
    let ageRatings: [String]
    
    /// Other files of the same game on the server: discs, regions, revisions.
    let siblingIds: [Int]

    var platform: Platform? = nil

    /// Cover for lists, tables, grid cards and search rows. Prefers the small variant from the
    /// user's own server, which is roughly a tenth of the size of the third party cover.
    var listCoverURL: String? {
        coverURLSmall ?? coverURLLarge ?? remoteFallbackCover
    }

    /// Cover for the detail hero, where the large variant is worth the extra bytes.
    var detailCoverURL: String? {
        coverURLLarge ?? remoteFallbackCover ?? coverURLSmall
    }

    /// `urlCover` is only usable when it points at a real remote cover. The server also reports
    /// values like `file://roms/mame2003/downloaded_images/88games.png`, which never load.
    private var remoteFallbackCover: String? {
        guard let urlCover, urlCover.hasPrefix("http://") || urlCover.hasPrefix("https://") else {
            return nil
        }
        return urlCover
    }

    init(
        id: Int,
        name: String,
        slug: String = "",
        summary: String? = nil,
        platformId: Int,
        urlCover: String? = nil,
        coverURLSmall: String? = nil,
        coverURLLarge: String? = nil,
        releaseYear: Int? = nil,
        isFavourite: Bool = false,
        hasRetroAchievements: Bool = false,
        retroAchievementsGameId: Int? = nil,
        isPlayable: Bool = false,
        lastPlayed: Date? = nil,
        sizeBytes: Int? = nil,
        createdAt: String? = nil,
        rating: Double? = nil,
        languages: [String] = [],
        regions: [String] = [],
        fileName: String? = nil,
        platformSlug: String? = nil,
        genres: [String] = [],
        franchises: [String] = [],
        companies: [String] = [],
        ageRatings: [String] = [],
        siblingIds: [Int] = []
    ) {
        self.id = id
        self.name = name
        self.slug = slug
        self.summary = summary
        self.platformId = platformId
        self.urlCover = urlCover
        self.coverURLSmall = coverURLSmall
        self.coverURLLarge = coverURLLarge
        self.releaseYear = releaseYear
        self.isFavourite = isFavourite
        self.hasRetroAchievements = hasRetroAchievements
        self.retroAchievementsGameId = retroAchievementsGameId
        self.isPlayable = isPlayable
        self.lastPlayed = lastPlayed
        self.sizeBytes = sizeBytes
        self.createdAt = createdAt
        self.rating = rating
        self.languages = languages
        self.regions = regions
        self.fileName = fileName
        self.platformSlug = platformSlug
        self.genres = genres
        self.franchises = franchises
        self.companies = companies
        self.ageRatings = ageRatings
        self.siblingIds = siblingIds
    }
}

/// Metadata for an achievement supplied by RetroAchievements through RomM.
struct RetroAchievement: Identifiable, Equatable {
    let id: String
    /// The RetroAchievements badge name. The server reports unlocks keyed by this
    /// value rather than by `id`, so it is what earned lookups have to match on.
    let badgeId: String?
    let title: String
    let description: String?
    let points: Int?
    let badgeURL: String?
    let lockedBadgeURL: String?
    let displayOrder: Int?
}

struct RomDetails: Identifiable, Equatable {
    let id: Int
    let name: String
    let fileName: String?
    let fsNameNoExt: String?
    let fsName: String?
    let summary: String?
    let urlCover: String?
    /// Cover on the user's own server, 240x360. Already absolute and ready for Kingfisher.
    let coverURLSmall: String?
    /// Cover on the user's own server, 600x900. Already absolute and ready for Kingfisher.
    let coverURLLarge: String?
    let platformId: Int
    let isFavourite: Bool
    let hasRetroAchievements: Bool
    let retroAchievementsGameId: Int?
    let retroAchievements: [RetroAchievement]
    let genre: [String]
    let developer: String?
    let publisher: String?
    let releaseDate: Date?
    let pathManual: String?
    let sizeBytes: Int?
    let sha1Hash: String?
    let md5Hash: String?
    let crcHash: String?
    let franchises: [String]
    
    // Extended metadata from metadatum object
    let companies: [String]
    let gameModes: [String]
    let ageRatings: [String]
    let averageRating: Double?
    let platformDisplayName: String
    let siblings: [SiblingRom]
    /// The server still lists the ROM but no longer has its file, so a
    /// download can only fail.
    let isMissingFromServer: Bool

    /// Cover for the detail hero, see `Rom.detailCoverURL`.
    var detailCoverURL: String? {
        coverURLLarge ?? remoteFallbackCover ?? coverURLSmall
    }

    /// Cover for list sized presentations of this ROM, see `Rom.listCoverURL`.
    var listCoverURL: String? {
        coverURLSmall ?? coverURLLarge ?? remoteFallbackCover
    }

    /// See `Rom.remoteFallbackCover`, `urlCover` can be a `file://` value that never loads.
    private var remoteFallbackCover: String? {
        guard let urlCover, urlCover.hasPrefix("http://") || urlCover.hasPrefix("https://") else {
            return nil
        }
        return urlCover
    }

    init(
        id: Int,
        name: String,
        fileName: String? = nil,
        fsNameNoExt: String? = nil,
        fsName: String? = nil,
        summary: String? = nil,
        urlCover: String? = nil,
        coverURLSmall: String? = nil,
        coverURLLarge: String? = nil,
        platformId: Int,
        isFavourite: Bool = false,
        hasRetroAchievements: Bool = false,
        retroAchievementsGameId: Int? = nil,
        retroAchievements: [RetroAchievement] = [],
        genre: [String] = [],
        developer: String? = nil,
        publisher: String? = nil,
        releaseDate: Date? = nil,
        pathManual: String? = nil,
        sizeBytes: Int? = nil,
        sha1Hash: String? = nil,
        md5Hash: String? = nil,
        crcHash: String? = nil,
        franchises: [String] = [],
        companies: [String] = [],
        gameModes: [String] = [],
        ageRatings: [String] = [],
        averageRating: Double? = nil,
        platformDisplayName: String,
        siblings: [SiblingRom] = [],
        isMissingFromServer: Bool = false
    ) {
        self.id = id
        self.name = name
        self.fileName = fileName
        self.fsNameNoExt = fsNameNoExt
        self.fsName = fsName
        self.summary = summary
        self.urlCover = urlCover
        self.coverURLSmall = coverURLSmall
        self.coverURLLarge = coverURLLarge
        self.platformId = platformId
        self.isFavourite = isFavourite
        self.hasRetroAchievements = hasRetroAchievements
        self.retroAchievementsGameId = retroAchievementsGameId
        self.retroAchievements = retroAchievements
        self.genre = genre
        self.developer = developer
        self.publisher = publisher
        self.releaseDate = releaseDate
        self.pathManual = pathManual
        self.sizeBytes = sizeBytes
        self.sha1Hash = sha1Hash
        self.md5Hash = md5Hash
        self.crcHash = crcHash
        self.franchises = franchises
        self.companies = companies
        self.gameModes = gameModes
        self.ageRatings = ageRatings
        self.averageRating = averageRating
        self.platformDisplayName = platformDisplayName
        self.siblings = siblings
        self.isMissingFromServer = isMissingFromServer
    }
}

// MARK: - ROM Filter Parameters
struct RomFilters {
    // Toggle filters
    let matched: Bool?
    let favourite: Bool?
    let duplicate: Bool?
    let playable: Bool?
    let missing: Bool?
    let hasRa: Bool?
    let verified: Bool?
    let lastPlayed: Bool?

    /// Limits the list to one smart collection. Not a user facing filter.
    let smartCollectionId: Int?

    // Selection filters
    let selectedGenre: String?
    let selectedFranchise: String?
    let selectedCollection: String?
    let selectedCompany: String?
    let selectedAgeRating: String?
    let selectedStatus: String?
    let selectedRegion: String?
    let selectedLanguage: String?
    
    init(
        matched: Bool? = nil,
        favourite: Bool? = nil,
        duplicate: Bool? = nil,
        playable: Bool? = nil,
        missing: Bool? = nil,
        hasRa: Bool? = nil,
        verified: Bool? = nil,
        lastPlayed: Bool? = nil,
        smartCollectionId: Int? = nil,
        selectedGenre: String? = nil,
        selectedFranchise: String? = nil,
        selectedCollection: String? = nil,
        selectedCompany: String? = nil,
        selectedAgeRating: String? = nil,
        selectedStatus: String? = nil,
        selectedRegion: String? = nil,
        selectedLanguage: String? = nil
    ) {
        self.matched = matched
        self.favourite = favourite
        self.duplicate = duplicate
        self.playable = playable
        self.missing = missing
        self.hasRa = hasRa
        self.verified = verified
        self.lastPlayed = lastPlayed
        self.smartCollectionId = smartCollectionId
        self.selectedGenre = selectedGenre
        self.selectedFranchise = selectedFranchise
        self.selectedCollection = selectedCollection
        self.selectedCompany = selectedCompany
        self.selectedAgeRating = selectedAgeRating
        self.selectedStatus = selectedStatus
        self.selectedRegion = selectedRegion
        self.selectedLanguage = selectedLanguage
    }
    
    
    // Check if any filters are active
    var hasActiveFilters: Bool {
        return matched != nil ||
               favourite != nil ||
               duplicate != nil ||
               playable != nil ||
               missing != nil ||
               hasRa != nil ||
               verified != nil ||
               lastPlayed != nil ||
               selectedGenre != nil ||
               selectedFranchise != nil ||
               selectedCollection != nil ||
               selectedCompany != nil ||
               selectedAgeRating != nil ||
               selectedStatus != nil ||
               selectedRegion != nil ||
               selectedLanguage != nil
    }
    
    // Empty filters (no filtering applied)
    nonisolated static let empty = RomFilters()
}
