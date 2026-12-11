//
//  TVPlatformRow.swift
//  romm
//
//  A platform annotated with whether this build ships a core for it, shared
//  between the Home screen's platform shelf and the Platforms tab.
//

import Foundation

struct TVPlatformRow: Identifiable, Equatable {
    let platform: Platform
    let hasCore: Bool
    var id: Int { platform.id }
}
