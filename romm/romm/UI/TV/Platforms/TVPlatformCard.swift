//
//  TVPlatformCard.swift
//  romm
//
//  The grid cell for one platform, shared between the Home screen's platform
//  shelf and the Platforms tab. A 16:9 tile in RomM's purple, holding only
//  the platform's own logo, the system card lift and parallax
//  (`.buttonStyle(.card)`) instead of a hand-made scale, and a calm caption
//  underneath that never moves.
//

import SwiftUI

struct TVPlatformCard: View {
    let row: TVPlatformRow
    let dependencies: TVDependencies
    /// Reports this card's focus to a parent that shows a cover-backed screen background.
    var onFocusChange: (Bool) -> Void = { _ in }

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 3) {
            NavigationLink {
                TVLibraryGridView(
                    viewModel: TVLibraryGridViewModel(
                        source: .platform(row.platform),
                        getRomsWithFiltersUseCase: dependencies.makeGetRomsWithFiltersUseCase(),
                        localROMRepository: dependencies.localROMRepository
                    ),
                    dependencies: dependencies
                )
            } label: {
                tile
            }
            .buttonStyle(.card)
            .focused($isFocused)

            Text(PlatformShortName.shortName(forSlug: row.platform.slug, fallback: row.platform.displayName))
                .font(RommTypography.body)
                .fontWeight(.semibold)
                .foregroundStyle(isFocused ? .primary : .secondary)
                .lineLimit(2)

            Text(countLine)
                .font(RommTypography.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .zIndex(isFocused ? 1 : 0)
        .onChange(of: isFocused) { _, focused in
            onFocusChange(focused)
        }
    }

    private var countLine: String {
        "\(row.platform.romCount) game\(row.platform.romCount == 1 ? "" : "s")"
    }

    /// `GeometryReader` wraps the whole tile, with `.aspectRatio(.fit)` applied to the reader
    /// itself rather than its content: nesting a reader *inside* an aspect-ratio-fit ZStack
    /// previously left one random card's content unmeasured (and blank) depending on load
    /// timing, since the two views were each waiting on the other to settle a size first.
    private var tile: some View {
        GeometryReader { _ in
            ZStack {
                RommColors.accent
                platformIcon
                    .padding(36)

                if !row.isPlayable {
                    notPlayableLabel
                }
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: RommRadii.card, style: .continuous))
    }

    @ViewBuilder
    private var platformIcon: some View {
        if PlatformIcon.hasIcon(for: row.platform.slug) {
            Image(PlatformIcon.assetName(for: row.platform.slug))
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: row.isPlayable ? "gamecontroller.fill" : "gamecontroller")
                .font(.system(size: 48))
                .foregroundStyle(.white.opacity(0.8))
        }
    }

    private var notPlayableLabel: some View {
        VStack {
            Spacer()
            HStack {
                Text("Not playable on Apple TV")
                    .font(RommTypography.caption)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.6), in: Capsule())
                Spacer()
            }
        }
        .padding(16)
    }
}

struct TVPlatformCardSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 3) {
            RoundedRectangle(cornerRadius: RommRadii.card, style: .continuous)
                .fill(Color.gray.opacity(0.15))
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
            RoundedRectangle(cornerRadius: RommRadii.thumbnail, style: .continuous)
                .fill(Color.gray.opacity(0.12))
                .frame(width: 120, height: 18)
            RoundedRectangle(cornerRadius: RommRadii.thumbnail, style: .continuous)
                .fill(Color.gray.opacity(0.1))
                .frame(width: 80, height: 14)
        }
    }
}
