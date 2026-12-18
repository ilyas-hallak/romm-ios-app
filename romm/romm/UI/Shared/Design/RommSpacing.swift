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

    /// Tightest gap: an icon next to its label, a caption under a value.
    static var tightSpacing: CGFloat {
        #if os(tvOS)
        8
        #else
        4
        #endif
    }

    /// Internal gap within a compact row or list item.
    static var rowSpacing: CGFloat {
        #if os(tvOS)
        16
        #else
        8
        #endif
    }

    /// Vertical rhythm between a screen's content blocks, so blocks at the
    /// same level (title, metadata, description, actions, lists) land the
    /// same distance apart.
    static var contentSpacing: CGFloat {
        #if os(tvOS)
        24
        #else
        12
        #endif
    }

    /// Density for the tvOS Settings screens (#49): the system Settings app's
    /// scale, not the spacious defaults `sectionSpacing`/`cardSpacing` give a
    /// focus-driven detail screen. Kept separate so those stay untouched.
    static var settingsSectionSpacing: CGFloat {
        #if os(tvOS)
        28
        #else
        16
        #endif
    }

    static var settingsGroupSpacing: CGFloat {
        #if os(tvOS)
        12
        #else
        8
        #endif
    }
}
