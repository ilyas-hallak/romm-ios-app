//
//  PaginatedRomsResponse.swift
//  romm
//
//  Created by Ilyas Hallak on 08.08.25.
//

import Foundation

struct PaginatedRomsResponse {
    let roms: [Rom]
    let total: Int
    let limit: Int
    let offset: Int
    let hasMore: Bool
    /// Where each letter starts in the full result, "#" for everything else.
    /// Empty when the result is not sorted by name.
    let charIndex: [String: Int]
    
    init(roms: [Rom], total: Int, limit: Int, offset: Int, charIndex: [String: Int] = [:]) {
        self.roms = roms
        self.total = total
        self.limit = limit
        self.offset = offset
        self.hasMore = (offset + limit) < total
        self.charIndex = Self.letterOffsets(from: charIndex)
    }

    /// The server names letters in lowercase and digits as "0".
    private static func letterOffsets(from serverIndex: [String: Int]) -> [String: Int] {
        let pairs = serverIndex.map { key, offset in
            (key.first?.isLetter == true ? key.uppercased() : "#", offset)
        }
        return Dictionary(pairs, uniquingKeysWith: min)
    }
}
