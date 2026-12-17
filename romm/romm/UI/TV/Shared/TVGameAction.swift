//
//  TVGameAction.swift
//  romm
//
//  A secondary action for one game, shared by the detail screen's "…" menu
//  and the Downloads tab's context menu so the two never disagree. Reading
//  the manual (#332) and choosing a disc (#337) become new cases here once
//  they ship.
//

import Foundation

enum TVGameAction: Identifiable {
    case toggleFavourite(isFavourite: Bool)
    case delete

    var id: String {
        switch self {
        case .toggleFavourite: "toggleFavourite"
        case .delete: "delete"
        }
    }

    /// Which actions apply to a game right now, in display order. `canDelete`
    /// is true only once the game is actually on this Apple TV. Pass
    /// `includeFavourite: false` where a dedicated favourite button already
    /// covers it, e.g. the detail screen's menu.
    static func available(isFavourite: Bool, canDelete: Bool, includeFavourite: Bool = true) -> [TVGameAction] {
        var actions: [TVGameAction] = []
        if includeFavourite {
            actions.append(.toggleFavourite(isFavourite: isFavourite))
        }
        if canDelete {
            actions.append(.delete)
        }
        return actions
    }
}
