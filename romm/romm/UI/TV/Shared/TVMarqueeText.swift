//
//  TVMarqueeText.swift
//  romm
//
//  A single line of text that scrolls horizontally while `isActive`, for a
//  title too long to read in the space it's given. Ping-pongs rather than
//  looping, matching tvOS's own focused-title marquee.
//

import SwiftUI
import UIKit

struct TVMarqueeText: View {
    let text: String
    let font: Font
    let measuringFont: UIFont
    let containerWidth: CGFloat
    let isActive: Bool

    @State private var scrolled = false

    private var textWidth: CGFloat {
        (text as NSString).size(withAttributes: [.font: measuringFont]).width
    }

    private var scrollDistance: CGFloat {
        max(textWidth - containerWidth, 0)
    }

    var body: some View {
        Text(text)
            .font(font)
            .lineLimit(1)
            .fixedSize()
            .frame(width: containerWidth, alignment: .leading)
            .offset(x: scrolled ? -scrollDistance : 0)
            .clipped()
            .onAppear { startIfNeeded() }
            .onChange(of: isActive) { _, active in
                active ? startIfNeeded() : stop()
            }
    }

    private func startIfNeeded() {
        guard isActive, scrollDistance > 0 else { return }
        withAnimation(
            .linear(duration: max(Double(scrollDistance) / 40, 2))
                .delay(1)
                .repeatForever(autoreverses: true)
        ) {
            scrolled = true
        }
    }

    private func stop() {
        withAnimation(.linear(duration: 0.2)) {
            scrolled = false
        }
    }
}
