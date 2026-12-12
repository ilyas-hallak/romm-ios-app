//
//  TVPlatformCard.swift
//  romm
//
//  The grid cell for one platform, shared between the Home screen's platform
//  shelf and the Platforms tab.
//

import SwiftUI

struct TVPlatformCard: View {
    let row: TVPlatformRow

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 4) {
            RoundedRectangle(cornerRadius: RommRadii.card, style: .continuous)
                .fill(Color.gray.opacity(0.2))
                .frame(height: 160)
                .overlay(
                    platformIcon
                        .padding(24)
                )
                .opacity(row.hasCore ? 1 : 0.4)
            Text(row.platform.displayName)
                .font(RommTypography.headline)
                .lineLimit(2)
        }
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
                .foregroundStyle(.secondary)
        }
    }
}

struct TVPlatformCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 4) {
            RoundedRectangle(cornerRadius: RommRadii.card, style: .continuous)
                .fill(Color.gray.opacity(0.15))
                .frame(height: 160)
            RoundedRectangle(cornerRadius: RommRadii.thumbnail, style: .continuous)
                .fill(Color.gray.opacity(0.12))
                .frame(width: 120, height: 18)
        }
    }
}
