//
//  TVPlatformRow.swift
//  romm
//
//  A platform annotated with whether it can be played, shared
//  between the Home screen's platform shelf and the Platforms tab.
//

import Foundation

struct TVPlatformRow: Identifiable, Equatable {
    let platform: Platform
    let isPlayable: Bool
    /// ROMs of this platform already on this Apple TV, for the card's "M on this Apple TV" count.
    let downloadedCount: Int
    var id: Int { platform.id }

    /// Platforms with at least one ROM, annotated with whether they can be played and
    /// ordered or filtered the same way everywhere this row type is used:
    /// the Home platform shelf and the Platforms tab.
    static func visibleRows(
        from platforms: [Platform],
        platformCores: TVPlatformCores,
        showOnlyPlayable: Bool,
        downloadedCounts: [String: Int] = [:]
    ) -> [TVPlatformRow] {
        var rows = platforms
            .filter { $0.romCount > 0 }
            .map {
                TVPlatformRow(
                    platform: $0,
                    isPlayable: platformCores.isPlayable($0.slug),
                    downloadedCount: downloadedCounts[$0.slug] ?? 0
                )
            }

        if showOnlyPlayable {
            rows = rows.filter(\.isPlayable)
        } else {
            rows.sort { $0.isPlayable && !$1.isPlayable }
        }

        return rows
    }
}
