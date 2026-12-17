//
//  TVLibraryFilterOptions.swift
//  romm
//
//  Filter toggles for the Apple TV platform library grid (#336).
//

import Foundation

struct TVLibraryFilterOptions: Equatable, Codable {
    var downloadedOnly: Bool = false
    var favouritesOnly: Bool = false

    static let none = TVLibraryFilterOptions()

    var isActive: Bool {
        downloadedOnly || favouritesOnly
    }
}
