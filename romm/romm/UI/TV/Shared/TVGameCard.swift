//
//  TVGameCard.swift
//  romm-tv
//
//  Cover + title used by the home shelves, the platform library grid, the
//  Downloads tab and Continue Playing, so all four share one focus/lift
//  look. Only the cover scales and casts a shadow on focus, the metadata
//  below stays put so it never jumps or hides behind the lifted cover.
//

import SwiftUI

struct TVGameCard: View {
    @Environment(\.isFocused) private var isFocused

    let title: String
    let coverURL: URL?
    var platformSlug: String? = nil
    var releaseYear: Int? = nil
    var rating: Double? = nil
    var isFavourite: Bool = false
    var isOnThisAppleTV: Bool = false
    /// tvOS purged this game's files and a click is redownloading them again.
    var isRedownloading: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 3) {
            cover
            metadata
        }
        .zIndex(isFocused ? 1 : 0)
    }

    private var cover: some View {
        TVCoverImage(url: coverURL, cornerRadius: RommRadii.card)
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                if isFavourite {
                    Image(systemName: "heart.fill")
                        .font(.title3)
                        .foregroundStyle(.white, .red)
                        .padding(10)
                        .accessibilityLabel("Favourite")
                }
            }
            .overlay(alignment: .topTrailing) {
                if isOnThisAppleTV {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.white, RommColors.success)
                        .padding(10)
                        .accessibilityLabel("On this Apple TV")
                }
            }
            .overlay {
                if isRedownloading {
                    ZStack {
                        Color.black.opacity(0.45)
                        ProgressView()
                            .tint(.white)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: RommRadii.card))
                    .accessibilityLabel("Downloading again")
                }
            }
            .shadow(
                color: .black.opacity(isFocused ? 0.5 : 0.2),
                radius: isFocused ? 24 : 6,
                y: isFocused ? 16 : 3
            )
            .scaleEffect(isFocused ? 1.06 : 1)
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: isFocused)
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(RommTypography.body)
                .fontWeight(.semibold)
                .foregroundStyle(isFocused ? .primary : .secondary)
                .lineLimit(1)

            if platformSlug != nil || releaseYear != nil || rating != nil {
                HStack(spacing: 10) {
                    if let platformSlug {
                        Text(platformSlug)
                            .lineLimit(1)
                    }
                    if let releaseYear {
                        Text(releaseYear.description)
                    }
                    if let rating {
                        HStack(spacing: 3) {
                            Image(systemName: "star.fill")
                                .foregroundStyle(.yellow)
                            Text(String(format: "%.1f", rating))
                        }
                    }
                }
                .font(RommTypography.caption)
                .foregroundStyle(.secondary)
            }
        }
    }
}
