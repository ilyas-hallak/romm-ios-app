//
//  RommSpacing.swift
//  romm
//
//  Shared spacing tokens. iOS keeps its current values, tvOS gets the
//  larger spacing a focus-driven, 10-foot UI needs.
//

import SwiftUI

enum RommSpacing {
    static var cardSpacing: CGFloat {
        #if os(tvOS)
        48
        #else
        12
        #endif
    }

    static var sectionSpacing: CGFloat {
        #if os(tvOS)
        60
        #else
        24
        #endif
    }

    // tvOS overscan-safe margin (Apple HIG: 60pt top/bottom, 80pt left/right).
    static var screenMarginHorizontal: CGFloat {
        #if os(tvOS)
        80
        #else
        16
        #endif
    }

    static var screenMarginVertical: CGFloat {
        #if os(tvOS)
        60
        #else
        16
        #endif
    }
}
