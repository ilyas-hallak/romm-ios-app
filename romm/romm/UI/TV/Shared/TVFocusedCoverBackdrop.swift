//
//  TVFocusedCoverBackdrop.swift
//  romm
//
//  Screen background for a grid: a blurred, dimmed cover of whichever item
//  currently has focus, in RomM's palette, over the plain background when
//  nothing has a cover yet (loading, or focus hasn't settled).
//

import SwiftUI

struct TVFocusedCoverBackdrop: View {
    let coverURL: String?
    /// How strongly the blurred cover is dimmed towards `RommColors.background`. Raised above
    /// the default on screens with a calm purple banner of their own, where the cover's colors
    /// would otherwise fight it.
    var dimOpacity: Double = 0.78

    var body: some View {
        ZStack {
            RommColors.background
            if let coverURL {
                TVCoverImage(url: URL(string: coverURL))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .blur(radius: 60)
                    .overlay(RommColors.background.opacity(dimOpacity))
                    .id(coverURL)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: coverURL)
        .ignoresSafeArea()
    }
}
