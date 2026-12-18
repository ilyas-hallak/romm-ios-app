//
//  RomMetadataFormatter.swift
//  romm
//
//  Pure formatting for ROM metadata (genres, franchise, ratings, ...), kept
//  separate from any view so it can be shared across platforms and tested
//  without SwiftUI.
//

import Foundation

enum RomMetadataFormatter {
    struct Field: Identifiable, Equatable {
        let id: String
        let label: String
        let value: String
    }

    /// Developer, publisher and release year joined for a compact credits line, skipping
    /// whichever are missing and a publisher that just repeats the developer.
    static func creditsLine(developer: String?, publisher: String?, releaseYear: Int?) -> String? {
        var parts: [String] = []
        if let developer, !developer.isEmpty { parts.append(developer) }
        if let publisher, !publisher.isEmpty, publisher != developer { parts.append(publisher) }
        if let releaseYear { parts.append(String(releaseYear)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// Metadata fields in display priority order, with empty ones left out.
    static func fields(
        genres: [String],
        franchises: [String],
        gameModes: [String],
        regions: [String],
        languages: [String],
        ageRatings: [String],
        averageRating: Double?,
        maxValuesShown: Int = 3
    ) -> [Field] {
        var fields: [Field] = []
        func addList(id: String, label: String, values: [String]) {
            guard !values.isEmpty else { return }
            fields.append(Field(id: id, label: label, value: joined(values, maxShown: maxValuesShown)))
        }

        addList(id: "genres", label: "Genres", values: genres)
        addList(id: "franchises", label: "Franchise", values: franchises)
        addList(id: "gameModes", label: "Game Modes", values: gameModes)
        addList(id: "regions", label: "Regions", values: regions)
        addList(id: "languages", label: "Languages", values: languages)
        addList(id: "ageRatings", label: "Age Rating", values: ageRatings)
        if let averageRating {
            fields.append(Field(id: "rating", label: "Rating", value: ratingText(averageRating)))
        }
        return fields
    }

    static func ratingText(_ rating: Double) -> String {
        String(format: "%.1f / 100", rating)
    }

    /// Rounded to a whole number for the hero's rating chip, e.g. "★ 94".
    static func ratingBadgeText(_ rating: Double) -> String {
        "★ \(Int(rating.rounded()))"
    }

    /// Platform, release year and file size joined for the hero's eyebrow
    /// line, skipping whichever is missing.
    static func eyebrowLine(platformDisplayName: String?, releaseYear: Int?, sizeBytes: Int?) -> String? {
        var parts: [String] = []
        if let platformDisplayName, !platformDisplayName.isEmpty { parts.append(platformDisplayName) }
        if let releaseYear { parts.append(String(releaseYear)) }
        if let sizeBytes { parts.append(ByteCountFormatter.string(fromByteCount: Int64(sizeBytes), countStyle: .file)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func joined(_ values: [String], maxShown: Int) -> String {
        guard values.count > maxShown else { return values.joined(separator: ", ") }
        let shown = values.prefix(maxShown).joined(separator: ", ")
        return "\(shown) +\(values.count - maxShown)"
    }
}
