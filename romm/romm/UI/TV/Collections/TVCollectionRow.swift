//
//  TVCollectionRow.swift
//  romm
//
//  One collection card on the Library tab, for the user's own collections
//  and the server's smart ones alike.
//

import Foundation

struct TVCollectionRow: Identifiable, Equatable {
    let collectionId: Int
    let isSmart: Bool
    let isFavorite: Bool
    let name: String
    let romIds: Set<Int>
    let romCount: Int
    /// Up to three covers for the tile's mosaic.
    let coverURLs: [URL]
    /// ROMs of this collection already on this Apple TV.
    let downloadedCount: Int

    /// Smart and regular collections are numbered separately on the server.
    var id: String { "\(isSmart ? "smart" : "user")-\(collectionId)" }

    static let mosaicSize = 3

    init(collection: Collection, downloadedRomIds: Set<Int>, resolver: CoverURLResolver) {
        self.collectionId = collection.id
        self.isSmart = collection.isSmart
        self.isFavorite = collection.isFavorite
        self.name = collection.name
        self.romIds = collection.romIds
        self.romCount = collection.romCount
        self.coverURLs = Self.resolvedCovers(collection.pathCoversSmall, resolver: resolver)
        self.downloadedCount = collection.romIds.intersection(downloadedRomIds).count
    }

    private static func resolvedCovers(_ paths: [String], resolver: CoverURLResolver) -> [URL] {
        paths
            .compactMap { resolver.absoluteURLString(for: $0).flatMap(URL.init) }
            .prefix(mosaicSize)
            .map { $0 }
    }
}

/// One horizontal shelf on the Collections side of the Library tab.
struct TVCollectionSection: Identifiable, Equatable {
    let title: String
    let rows: [TVCollectionRow]
    var id: String { title }
}
