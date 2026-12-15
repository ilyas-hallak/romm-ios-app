//
//  TVGameScreenshotImage.swift
//  romm-tv
//
//  A save state's or save's screenshot: the local bytes when the screen has
//  no server list to show one from (offline fallback), the server's picture
//  otherwise.
//

import SwiftUI
import Kingfisher

struct TVGameScreenshotImage: View {
    let localData: Data?
    let remoteURLString: String?

    var body: some View {
        if let localData, let uiImage = UIImage(data: localData) {
            Image(uiImage: uiImage)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            Color.clear
                .overlay {
                    KFImage(remoteURLString.flatMap(URL.init))
                        .resizable()
                        .placeholder { placeholder }
                        .aspectRatio(contentMode: .fill)
                }
        }
    }

    private var placeholder: some View {
        LinearGradient(
            colors: [RommColors.accent.opacity(0.4), RommColors.accent.opacity(0.15)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay(
            Image(systemName: "photo")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.6))
        )
    }
}
