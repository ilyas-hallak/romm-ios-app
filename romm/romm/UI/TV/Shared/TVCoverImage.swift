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
                        Color.gray.opacity(0.25)
                            .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
                    }
                    .aspectRatio(contentMode: .fill)
            }
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}
