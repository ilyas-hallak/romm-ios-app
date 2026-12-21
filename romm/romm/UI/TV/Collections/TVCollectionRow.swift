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

extension TVCollectionRow {
    /// Collections with at least one game, favourites first, then by name.
    static func rows(
        from collections: [Collection],
        downloadedRomIds: Set<Int>,
        resolver: CoverURLResolver
    ) -> [TVCollectionRow] {
        collections
            .filter { $0.romCount > 0 }
            .sorted { ($0.isFavorite ? 0 : 1, $0.name) < ($1.isFavorite ? 0 : 1, $1.name) }
            .map { TVCollectionRow(collection: $0, downloadedRomIds: downloadedRomIds, resolver: resolver) }
    }
}

/// One horizontal shelf on the Collections side of the Library tab.
struct TVCollectionSection: Identifiable, Equatable {
    let title: String
    let rows: [TVCollectionRow]
    var id: String { title }
}
