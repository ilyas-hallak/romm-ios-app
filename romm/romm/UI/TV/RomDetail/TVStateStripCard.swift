//
//  TVStateStripCard.swift
//  romm-tv
//
//  One entry in the Save States tab's horizontal strip of cards.
//

import SwiftUI

struct TVStateStripCard: View {
    @Environment(\.isFocused) private var isFocused

    let entry: TVStateEntry
    /// Set while this entry's state is being pulled from the server.
    let isResolving: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.tightSpacing) {
            TVGameScreenshotImage(localData: entry.localThumbnailData, remoteURLString: entry.screenshotURLString)
                .frame(width: 220, height: 124)
                .clipShape(RoundedRectangle(cornerRadius: RommRadii.thumbnail))
                .overlay {
                    if isResolving {
                        ZStack {
                            Color.black.opacity(0.4)
                            ProgressView()
                        }
                        .clipShape(RoundedRectangle(cornerRadius: RommRadii.thumbnail))
                    }
                }
                .shadow(color: .black.opacity(isFocused ? 0.5 : 0.2), radius: isFocused ? 16 : 4, y: isFocused ? 10 : 2)
                .scaleEffect(isFocused ? 1.06 : 1)
                .animation(.spring(response: 0.35, dampingFraction: 0.7), value: isFocused)

            Text(entry.updatedAt.formatted(date: .abbreviated, time: .shortened))
                .font(RommTypography.caption)
                .foregroundStyle(isFocused ? .primary : .secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            if entry.isLocal {
                Label("On this Apple TV", systemImage: "checkmark.circle.fill")
                    .font(RommTypography.caption)
                    .foregroundStyle(RommColors.success)
            } else if !entry.isSelectable {
                Text("Core can't load this")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 220, alignment: .leading)
        .opacity(entry.isSelectable ? 1 : 0.4)
    }
}
