//
//  TVCoverMosaic.swift
//  romm
//
//  A horizontal strip of covers, used as the dimmed backdrop behind a
//  platform's logo on its card and behind its library header.
//

import SwiftUI
import Kingfisher

struct TVCoverMosaic: View {
    let covers: [String]

    var body: some View {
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
}
