//
//  GameDisc.swift
//  romm
//
//  Tells from a file name which disc of which game a file holds. The server
//  lists every disc as a ROM of its own and has no field for its number.
//

import Foundation

struct GameDisc: Equatable {
    /// The file name without the disc, the same for all discs of a game. Keeps
    /// region and revision, so the discs of two releases never mix.
    let game: String
    let number: Int

    /// `nil` for a file that is not named as one of several discs.
    init?(fileName: String) {
        let stem = (fileName as NSString).deletingPathExtension
        let pattern = /(?:^|[^\p{L}\p{N}])[(\[]?(?:disc|disk|cd)[ _-]?0*([1-9][0-9]?)(?: ?of ?[0-9]+)?(?![\p{L}\p{N}])[)\]]?/.ignoresCase()
        guard let match = stem.firstMatch(of: pattern), let number = Int(match.1) else { return nil }
        self.number = number
        self.game = stem.replacingCharacters(in: match.range, with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .lowercased()
    }
}

/// The other discs of the running game that are on this device.
@MainActor
protocol PGameDiscSource {
    /// The disc the game was started from.
    var startedNumber: Int { get }
    /// Every disc on this device, the started one included.
    func availableNumbers() -> [Int]
    func fileURL(forDisc number: Int) throws -> URL
}
