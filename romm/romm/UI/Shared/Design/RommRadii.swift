//
//  RommRadii.swift
//  romm
//
//  Shared corner-radius tokens, matching the iPhone app's "squircle" look.
//

import SwiftUI

enum RommRadii {
    static var card: CGFloat {
        #if os(tvOS)
        20
        #else
        16
        #endif
    }

    static let field: CGFloat = 14
    static let thumbnail: CGFloat = 8
}
