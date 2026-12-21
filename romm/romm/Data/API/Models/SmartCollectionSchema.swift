//
//  SmartCollectionSchema.swift
//  romm
//
//  A rule based collection from `GET /api/collections/smart`. Only the
//  fields the app shows are decoded.
//

import Foundation

struct SmartCollectionSchema: Codable, Hashable {
    let id: Int
    let name: String
    let description: String?
    let romIds: Set<Int>
    let romCount: Int
    let pathCoversSmall: [String]
    let userId: Int
    let ownerUsername: String?
    let isPublic: Bool?

    enum CodingKeys: String, CodingKey {
        case id, name, description
        case romIds = "rom_ids"
        case romCount = "rom_count"
        case pathCoversSmall = "path_covers_small"
        case userId = "user_id"
        case ownerUsername = "owner_username"
        case isPublic = "is_public"
    }
}
