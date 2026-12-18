//
//  TVStateStripCard.swift
//  romm-tv
//
//  One entry in the strip of the most recent save states, shown right above
//  Play so resuming from an older state than the newest is one click away.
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
        }
    }
}
