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
import UIKit

struct TVGameCard: View {
    @Environment(\.isFocused) private var isFocused

    let title: String
    let coverURL: URL?
    var platformSlug: String? = nil
    var releaseYear: Int? = nil
    var rating: Double? = nil
    var isFavourite: Bool = false
    var isOnThisAppleTV: Bool = false
    /// Reports this card's focus to a parent that shows a cover-backed screen background.
    var onFocusChange: (Bool) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 3) {
            cover
            metadata
        }
        .zIndex(isFocused ? 1 : 0)
        .onChange(of: isFocused) { _, focused in
            onFocusChange(focused)
        }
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
            .shadow(
                color: .black.opacity(isFocused ? 0.5 : 0.2),
                radius: isFocused ? 24 : 6,
                y: isFocused ? 16 : 3
            )
            .scaleEffect(isFocused ? 1.06 : 1)
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: isFocused)
    }

    /// Matches `RommTypography.body` (tvOS, 29pt) + `.semibold`, kept as a `UIFont` so the
    /// marquee can measure the title's natural, unwrapped width.
    private static let titleMeasuringFont = UIFont.systemFont(ofSize: 29, weight: .semibold)
    /// Two lines of `RommTypography.body` plus its line spacing, so every card's title area
    /// takes the same height whether its title wraps to one line or two.
    private static let titleHeight: CGFloat = (titleMeasuringFont.lineHeight * 2).rounded(.up) + 8

    private func needsMarquee(containerWidth: CGFloat) -> Bool {
        guard containerWidth > 0 else { return false }
        let naturalWidth = (title as NSString).size(withAttributes: [.font: Self.titleMeasuringFont]).width
        return naturalWidth > containerWidth * 2
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geometry in
                titleView(containerWidth: geometry.size.width)
            }
            .frame(height: Self.titleHeight)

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

    @ViewBuilder
    private func titleView(containerWidth: CGFloat) -> some View {
        if isFocused, needsMarquee(containerWidth: containerWidth) {
            TVMarqueeText(
                text: title,
                font: RommTypography.body.weight(.semibold),
                measuringFont: Self.titleMeasuringFont,
                containerWidth: containerWidth,
                isActive: isFocused
            )
            .foregroundStyle(.primary)
        } else {
            Text(title)
                .font(RommTypography.body)
                .fontWeight(.semibold)
                .foregroundStyle(isFocused ? .primary : .secondary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                // Without this, a 2-line title gets truncated to 1 line: the proposed
                // height from the `GeometryReader` above isn't tall enough for Text to
                // commit to a second line, even though `titleHeight` has room for it.
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}
