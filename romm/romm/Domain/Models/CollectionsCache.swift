//
//  CollectionsCache.swift
//  romm
//
//  What the Apple TV keeps of the server's collections, so the Library tab
//  and a collection's grid still show something without a server.
//

import Foundation

struct CollectionsSnapshot: Codable, Equatable {
    let collections: [Collection]
    let smartCollections: [Collection]
}

/// The part of a ROM a collection grid needs to draw its card offline.
struct CachedCollectionRom: Codable, Equatable {
    let id: Int
    let name: String
    let platformId: Int
    let platformSlug: String?
    let coverURL: String?
    let releaseYear: Int?

    init(rom: Rom) {
        id = rom.id
        name = rom.name
        platformId = rom.platformId
        platformSlug = rom.platformSlug
        coverURL = rom.listCoverURL
        releaseYear = rom.releaseYear
    }

    func toRom() -> Rom {
        Rom(
            id: id,
            name: name,
            platformId: platformId,
            coverURLSmall: coverURL,
            releaseYear: releaseYear,
            isPlayable: true,
            platformSlug: platformSlug
        )
    }
}
