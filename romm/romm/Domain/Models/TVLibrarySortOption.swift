//
//  TVLibrarySortOption.swift
//  romm
//
//  Sort options for the Apple TV platform library grid (#336).
//

import Foundation

enum TVLibrarySortOption: String, CaseIterable, Identifiable, Hashable {
    case nameAscending
    case recentlyAdded
    case recentlyPlayed
    case rating

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nameAscending: return "Name A-Z"
        case .recentlyAdded: return "Recently Added"
        case .recentlyPlayed: return "Last Played"
        case .rating: return "Rating"
        }
    }

    var orderBy: String {
        switch self {
        case .nameAscending: return "name"
        case .recentlyAdded: return "id"
        case .recentlyPlayed: return "last_played"
        case .rating: return "average_rating"
        }
    }

    var orderDir: String {
        switch self {
        case .nameAscending: return "asc"
        case .recentlyAdded, .recentlyPlayed, .rating: return "desc"
        }
    }

    /// Only ROMs that were actually played belong in this sort, otherwise the never-played
    /// majority of the library would lead it in an arbitrary order.
    var requiresLastPlayedFilter: Bool {
        self == .recentlyPlayed
    }
}
