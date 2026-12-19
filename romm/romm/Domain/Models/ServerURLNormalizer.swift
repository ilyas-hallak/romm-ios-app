//
//  ServerURLNormalizer.swift
//  romm
//

import Foundation

/// Fills in a missing scheme on a server address, the way a browser address
/// bar would, so a bare host typed on a TV remote (no easy way to type `://`)
/// doesn't fail with a raw "unsupported URL" error.
enum ServerURLNormalizer {
    static func normalize(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("://") else { return trimmed }
        return "https://\(trimmed)"
    }
}
