//
//  TVPlatformCard.swift
//  romm
//
//  The grid cell for one platform, shared between the Home screen's platform
//  shelf and the Platforms tab. Same focus/lift look as TVGameCard: only the
//  tile scales and casts a shadow on focus, the title below stays put.
//

import SwiftUI

struct TVPlatformCard: View {
    @Environment(\.isFocused) private var isFocused

    let row: TVPlatformRow

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 3) {
            tile
            Text(row.platform.displayName)
                .font(RommTypography.body)
                .fontWeight(.semibold)
                .foregroundStyle(isFocused ? .primary : .secondary)
                .lineLimit(2)
        }
        .zIndex(isFocused ? 1 : 0)
    }

    private var tile: some View {
        RoundedRectangle(cornerRadius: RommRadii.card, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [RommColors.accent.opacity(0.5), RommColors.accent.opacity(0.2)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(height: 160)
            .overlay(platformIcon.padding(24))
            .opacity(row.hasCore ? 1 : 0.4)
            .shadow(
                color: .black.opacity(isFocused ? 0.5 : 0.2),
                radius: isFocused ? 24 : 6,
                y: isFocused ? 16 : 3
            )
            .scaleEffect(isFocused ? 1.06 : 1)
            .animation(.spring(response: 0.35, dampingFraction: 0.7), value: isFocused)
    }

    @ViewBuilder
    private var platformIcon: some View {
        if PlatformIcon.hasIcon(for: row.platform.slug) {
            Image(PlatformIcon.assetName(for: row.platform.slug))
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: row.hasCore ? "gamecontroller.fill" : "gamecontroller")
                .font(.system(size: 48))
                .foregroundStyle(.white.opacity(0.8))
        }
    }
}

struct TVPlatformCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 3) {
            RoundedRectangle(cornerRadius: RommRadii.card, style: .continuous)
                .fill(Color.gray.opacity(0.15))
                .frame(height: 160)
            RoundedRectangle(cornerRadius: RommRadii.thumbnail, style: .continuous)
                .fill(Color.gray.opacity(0.12))
                .frame(width: 120, height: 18)
        }
    }
}
