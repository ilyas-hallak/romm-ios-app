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
        KFImage(url)
            .resizable()
            .placeholder {
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(Color.gray.opacity(0.25))
                    .overlay(Image(systemName: "photo").foregroundStyle(.secondary))
            }
            .aspectRatio(contentMode: .fill)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }
}
