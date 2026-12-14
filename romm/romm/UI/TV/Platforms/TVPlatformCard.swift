//
//  TVPlatformCard.swift
//  romm
//
//  The grid cell for one platform, shared between the Home screen's platform
//  shelf and the Platforms tab. A 16:9 tile with a dimmed mosaic of a few of
//  the platform's covers behind its logo, the system card lift and parallax
//  (`.buttonStyle(.card)`) instead of a hand-made scale, and a calm caption
//  underneath that never moves.
//

import SwiftUI
import Kingfisher

struct TVPlatformCard: View {
    let row: TVPlatformRow
    let dependencies: TVDependencies

    @FocusState private var isFocused: Bool
    @State private var covers: [String] = []

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 3) {
            NavigationLink {
                TVPlatformLibraryView(
                    viewModel: TVPlatformLibraryViewModel(
                        platform: row.platform,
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

            Text(row.platform.displayName)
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
        .task(id: row.platform.id) {
            covers = await dependencies.platformCoverStore.covers(forPlatformId: row.platform.id)
        }
    }

    private var countLine: String {
        let games = "\(row.platform.romCount) game\(row.platform.romCount == 1 ? "" : "s")"
        guard row.downloadedCount > 0 else { return games }
        return "\(games) \u{00B7} \(row.downloadedCount) on this Apple TV"
    }

    /// `GeometryReader` wraps the whole tile, with `.aspectRatio(.fit)` applied to the reader
    /// itself rather than its content: nesting a reader *inside* an aspect-ratio-fit ZStack
    /// previously left one random card's content unmeasured (and blank) depending on load
    /// timing, since the two views were each waiting on the other to settle a size first.
    private var tile: some View {
        GeometryReader { _ in
            ZStack {
                mosaic
                Color.black.opacity(0.45)
                platformIcon
                    .padding(28)

                if !row.hasCore {
                    notPlayableLabel
                }
            }
        }
        .aspectRatio(16.0 / 9.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: RommRadii.card, style: .continuous))
    }

    @ViewBuilder
    private var mosaic: some View {
        if covers.isEmpty {
            LinearGradient(
                colors: [RommColors.accent.opacity(0.5), RommColors.accent.opacity(0.2)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            HStack(spacing: 0) {
                ForEach(covers.indices, id: \.self) { index in
                    KFImage(URL(string: covers[index]))
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                }
            }
            .background(RommColors.accent.opacity(0.3))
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
