//
//  RommTypography.swift
//  romm
//
//  Shared type roles. Same hierarchy as the iPhone app, scaled up on tvOS
//  so text stays readable from a 10-foot distance.
//

import SwiftUI

enum RommTypography {
    static var title: Font {
        #if os(tvOS)
        .system(size: 57, weight: .bold)
        #else
        .largeTitle.bold()
        #endif
    }

    static var heading: Font {
        #if os(tvOS)
        .system(size: 38, weight: .semibold)
        #else
        .title2.weight(.semibold)
        #endif
    }

    static var headline: Font {
        #if os(tvOS)
        .system(size: 31, weight: .semibold)
        #else
        .headline
        #endif
    }

    static var body: Font {
        #if os(tvOS)
        .system(size: 29)
        #else
        .body
        #endif
    }

    static var caption: Font {
        #if os(tvOS)
        .system(size: 23)
        #else
        .caption
        #endif
    }
}
