//
//  TVContinuePlayingRow.swift
//  romm-tv
//
//  Top row of Home: the games last played on this Apple TV. A click starts
//  the game right away instead of opening its detail screen.
//

import SwiftUI

struct TVContinuePlayingRow: View {
    let controller: TVContinuePlayingController
    let cardWidth: CGFloat

    var body: some View {
        if !controller.entries.isEmpty {
            VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 2) {
                TVHomeSectionHeader(title: "Continue Playing")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: RommSpacing.cardSpacing) {
                        ForEach(controller.entries) { entry in
                            Button {
                                Task { await controller.play(entry) }
                            } label: {
                                TVGameCard(
                                    title: entry.rom.name,
                                    coverURL: entry.rom.urlCover.flatMap(URL.init),
                                    platformSlug: entry.rom.platformSlug,
                                    isRedownloading: controller.isRedownloading(romId: entry.id)
                                )
                                .frame(width: cardWidth)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                // The focused card grows past the row, it must not be cut off.
                .scrollClipDisabled()
                // With only a card or two on the left, moving down from the
                // tab bar would otherwise skip this row.
                .focusSection()
            }
        }
    }
}
