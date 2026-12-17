//
//  TVDownloadsPlatformSection.swift
//  romm
//
//  Groups the Downloads tab by platform: the platform holding the most
//  recently played game first, then the rest by their own most recent play,
//  platforms nobody has played yet last, alphabetically by their header.
//

import Foundation

struct TVDownloadsPlatformSection: Identifiable {
    let platformSlug: String
    let displayName: String
    let roms: [DownloadedROM]

    var id: String { platformSlug }

    private var lastPlayedAt: Date? { roms.first?.lastPlayedAt }

    static func make(from downloadedROMs: [DownloadedROM]) -> [TVDownloadsPlatformSection] {
        let groupedBySlug = Dictionary(grouping: downloadedROMs, by: \.platformSlug)
        let sections = groupedBySlug.map { slug, roms -> TVDownloadsPlatformSection in
            let fallbackName = roms.first?.platformName ?? slug
            return TVDownloadsPlatformSection(
                platformSlug: slug,
                displayName: PlatformShortName.shortName(forSlug: slug, fallback: fallbackName),
                roms: DownloadSortOption.lastPlayed.apply(to: roms)
            )
        }
        return sections.sorted { lhs, rhs in
            switch (lhs.lastPlayedAt, rhs.lastPlayedAt) {
            case let (left?, right?):
                return left > right
            case (nil, nil):
                return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            case (nil, _):
                return false
            case (_, nil):
                return true
            }
        }
    }
}
