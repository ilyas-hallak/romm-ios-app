//
//  TVLibraryLetterJumpBar.swift
//  romm-tv
//
//  A-Z jump bar for large, name-sorted platform libraries (#336). A horizontal row of
//  focusable letters, scrollable since the full A-Z plus `#` doesn't fit on screen at once.
//

import SwiftUI

struct TVLibraryLetterJumpBar: View {
    let letters: [String]
    let selectedLetter: String?
    let onLetterTapped: (String) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: RommSpacing.cardSpacing / 3) {
                ForEach(letters, id: \.self) { letter in
                    Button {
                        onLetterTapped(letter)
                    } label: {
                        Text(letter)
                            .font(RommTypography.body)
                            .fontWeight(selectedLetter == letter ? .bold : .regular)
                            .frame(width: 60, height: 60)
                    }
                    .buttonStyle(.bordered)
                    .tint(selectedLetter == letter ? RommColors.accent : .gray)
                }
            }
        }
    }
}
