//
//  TVFavoriteStatusStore.swift
//  romm
//
//  Favourite overrides from toggling this session, read by every screen that
//  shows a favourite badge so they all update the moment one of them toggles,
//  without waiting on a reload from the server.
//

import Observation

@Observable
@MainActor
final class TVFavoriteStatusStore {
    private var overrides: [Int: Bool] = [:]

    func isFavourite(_ romId: Int, serverValue: Bool) -> Bool {
        overrides[romId] ?? serverValue
    }

    func setFavourite(_ romId: Int, isFavourite: Bool) {
        overrides[romId] = isFavourite
    }
}
