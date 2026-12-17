//
//  TVScreenshotPreview.swift
//  romm-tv
//
//  Full screen look at a save state's screenshot, reached through a card's
//  context menu so the regular click keeps resuming play. Dismissed with the
//  Menu button, same as any other full screen cover on tvOS.
//

import SwiftUI

struct TVScreenshotPreview: View {
    let localData: Data?
    let remoteURLString: String?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            TVGameScreenshotImage(localData: localData, remoteURLString: remoteURLString)
                .aspectRatio(contentMode: .fit)
                .padding(80)
        }
    }
}
