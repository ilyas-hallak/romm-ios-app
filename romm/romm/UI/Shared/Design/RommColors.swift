//
//  RommColors.swift
//  romm
//
//  Shared color tokens, mirroring the values the iPhone app already uses
//  (AccentColor, bg_color, SetupTheme) for platforms that can't load the
//  asset catalog those come from (tvOS isn't in that target).
//

import SwiftUI

enum RommColors {
    private static func rgb(_ hex: UInt32) -> Color {
        Color(
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255
        )
    }

    // Matches AccentColor / bg_color dark values from Assets.xcassets.
    static let accent = rgb(0x553E98)
    static let background = rgb(0x1D232F)

    /// `accent`, lightened for text placed directly on the blurred cover
    /// backdrop (RomDetail hero): full-strength purple reads too dark there.
    static let accentOnBackdrop = accent.mix(with: .white, by: 0.4)

    // Setup/pairing palette, matches SetupTheme.swift.
    static let setupTop = rgb(0x43377C)
    static let setupMid = rgb(0x382D68)
    static let setupBottom = rgb(0x2F2758)
    static let setupBlob = rgb(0x806CCA)
    static let coralLight = rgb(0xF9AC8D)
    static let coralDark = rgb(0xEE7C5E)
    static let onCoral = rgb(0x3A2352)
    static let amber = rgb(0xF6B25A)
    static let success = rgb(0x63DCA7)

    static var backgroundGradient: LinearGradient {
        LinearGradient(colors: [setupTop, setupMid, setupBottom], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static var coralGradient: LinearGradient {
        LinearGradient(colors: [coralLight, coralDark], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}
