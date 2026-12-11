//
//  TVGameCard.swift
//  romm-tv
//
//  Cover + title used by the home shelves, the platform library grid and the
//  Downloads tab, so the three screens share one focus/lift look.
//

import SwiftUI

struct TVGameCard: View {
    let title: String
    let coverURL: URL?
    var isOnThisAppleTV: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 4) {
            TVCoverImage(url: coverURL, cornerRadius: RommRadii.card)
                .aspectRatio(2.0 / 3.0, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if isOnThisAppleTV {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.white, RommColors.success)
                            .padding(10)
                            .accessibilityLabel("On this Apple TV")
                    }
                }
            Text(title)
                .font(RommTypography.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}
