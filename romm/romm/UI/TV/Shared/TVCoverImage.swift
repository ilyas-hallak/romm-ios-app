//
//  TVCoverImage.swift
//  romm-tv
//
//  A ROM or platform cover with a placeholder while it loads or when there
//  is none, used by the home grid, the library grid and the detail screen.
//

import SwiftUI
import Kingfisher

struct TVCoverImage: View {
    let url: URL?
    var cornerRadius: CGFloat = 12

    var body: some View {
        // Sized by the caller's frame, not by the image: a filled image or a
        // placeholder would otherwise spill over its grid neighbours.
        Color.clear
            .overlay {
                KFImage(url)
                    .resizable()
                    .placeholder {
                        LinearGradient(
                            colors: [RommColors.accent.opacity(0.5), RommColors.accent.opacity(0.2)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .overlay(
                            Image(systemName: "gamecontroller.fill")
                                .font(.system(size: 40))
                                .foregroundStyle(.white.opacity(0.6))
                        )
                    }
                    .aspectRatio(contentMode: .fill)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}
