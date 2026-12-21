//
//  CollectionFixtures.swift
//  rommTests
//

import Foundation
@testable import romm

extension Collection {
    static func fixture(
        id: Int,
        name: String,
        romIds: Set<Int>,
        isFavorite: Bool = false,
        isSmart: Bool = false,
        covers: [String] = []
    ) -> Collection {
        Collection(
            id: id,
            name: name,
            description: "",
            romIds: romIds,
            romCount: romIds.count,
            urlCover: nil,
            pathCoversSmall: covers,
            userId: 1,
            userUsername: "player",
            isPublic: false,
            isFavorite: isFavorite,
            isVirtual: false,
            isSmart: isSmart,
            createdAt: "",
            updatedAt: ""
        )
    }
}
