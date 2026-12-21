//
//  TVCollectionCard.swift
//  romm-tv
//
//  A 16:9 tile like the platform card, filled with a few of the
//  collection's covers side by side, with name and counts underneath.
//

import SwiftUI

struct TVCollectionCard<Destination: View>: View {
    let row: TVCollectionRow
    @ViewBuilder let destination: () -> Destination

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 3) {
            NavigationLink(destination: destination) {
                tile
            }
            .buttonStyle(.card)
            .focused($isFocused)

            Text(row.name)
                .font(RommTypography.body)
                .fontWeight(.semibold)
                .foregroundStyle(isFocused ? .primary : .secondary)
                .lineLimit(1)

            Text(countLine)
                .font(RommTypography.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .zIndex(isFocused ? 1 : 0)
    }

    private var countLine: String {
        let games = "\(row.romCount) game\(row.romCount == 1 ? "" : "s")"
        guard row.downloadedCount > 0 else { return games }
        return "\(games) \u{00B7} \(row.downloadedCount) on this Apple TV"
    }

    /// See `TVPlatformCard.tile` for why the reader wraps the whole tile.
    private var tile: some View {
        GeometryReader { _ in
            ZStack {
                RommColors.accent
                if row.coverURLs.isEmpty {
                    placeholderIcon
                } else {
                    mosaic
                }
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: RommRadii.card, style: .continuous))
    }

    /// Covers keep their 2:3 shape on a blurred copy of the first one, so a
    /// collection with a single game looks as calm as one with many.
    private var mosaic: some View {
        ZStack {
            TVCoverImage(url: row.coverURLs.first, cornerRadius: 0)
                .blur(radius: 30)
                .overlay(Color.black.opacity(0.35))

            HStack(spacing: 12) {
                ForEach(Array(row.coverURLs.enumerated()), id: \.offset) { _, url in
                    TVCoverImage(url: url, cornerRadius: RommRadii.thumbnail)
                        .aspectRatio(2.0 / 3.0, contentMode: .fit)
                        .shadow(color: .black.opacity(0.4), radius: 8, y: 4)
                }
            }
            .padding(.vertical, 18)
        }
    }

    private var placeholderIcon: some View {
        Image(systemName: iconName)
            .font(.system(size: 56))
            .foregroundStyle(.white.opacity(0.8))
    }

    private var iconName: String {
        if row.isFavorite { return "heart.fill" }
        return row.isSmart ? "wand.and.stars" : "square.stack.fill"
    }
}
