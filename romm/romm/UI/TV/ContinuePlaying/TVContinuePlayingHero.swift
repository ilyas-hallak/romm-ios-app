//
//  TVContinuePlayingHero.swift
//  romm-tv
//
//  Big banner above the Continue Playing shelf: the most recently played
//  game's cover as a backdrop, its title, and a Continue button that resumes
//  it from the newest save state, the same one-click resume the shelf's own
//  card already offers.
//

import SwiftUI

struct TVContinuePlayingHero: View {
    let controller: TVContinuePlayingController
    let entry: ContinuePlayingEntry
    var isFocused: FocusState<Bool>.Binding

    var body: some View {
        ZStack(alignment: .leading) {
            backdrop
            HStack(alignment: .center, spacing: RommSpacing.cardSpacing) {
                TVCoverImage(url: entry.rom.urlCover.flatMap(URL.init), cornerRadius: RommRadii.card)
                    .aspectRatio(2.0 / 3.0, contentMode: .fit)
                    .frame(width: 220)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Continue Playing")
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                    Text(controller.title(for: entry))
                        .font(RommTypography.title)
                        .lineLimit(2)
                    Text(entry.rom.platformName)
                        .font(RommTypography.body)
                        .foregroundStyle(.secondary)
                    Button("Continue") {
                        Task { await controller.play(entry) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(RommColors.accent)
                    .focused(isFocused)
                    .padding(.top, 8)
                }
            }
            .padding(RommSpacing.screenMarginHorizontal)
        }
        .frame(height: 480)
        .clipShape(RoundedRectangle(cornerRadius: RommRadii.card))
    }

    /// Same blurred-cover treatment the detail screen uses behind its own
    /// cover and metadata.
    private var backdrop: some View {
        TVCoverImage(url: entry.rom.urlCover.flatMap(URL.init))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .blur(radius: 40)
            .overlay(RommColors.background.opacity(0.55))
    }
}
