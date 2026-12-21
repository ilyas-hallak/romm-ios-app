//
//  TVLibrarySource.swift
//  romm
//
//  What the shared library grid lists: one platform or one collection.
//

import Foundation

enum TVLibrarySource: Equatable {
    case platform(Platform)
    case collection(TVCollectionRow)

    var title: String {
        switch self {
        case .platform(let platform): platform.displayName
        case .collection(let row): row.name
        }
    }

    var romCount: Int {
        switch self {
        case .platform(let platform): platform.romCount
        case .collection(let row): row.romCount
        }
    }

    /// Sort and filter are remembered per source. Platforms keep their bare id,
    /// so choices saved before collections existed still apply.
    var preferenceKey: String {
        switch self {
        case .platform(let platform): "\(platform.id)"
        case .collection(let row): row.id
        }
    }

    var platformId: Int? {
        guard case .platform(let platform) = self else { return nil }
        return platform.id
    }

    var collectionId: Int? {
        guard case .collection(let row) = self, !row.isSmart else { return nil }
        return row.collectionId
    }

    var smartCollectionId: Int? {
        guard case .collection(let row) = self, row.isSmart else { return nil }
        return row.collectionId
    }
}
