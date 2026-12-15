//
//  TVGameDataEntry.swift
//  romm
//
//  One server save state or save, ready for the Apple TV detail screen's
//  state strip and the full "Save States"/"Saves" list. Built by
//  `TVGameDataLoader` from the server list plus this device's local slots.
//

import Foundation

struct TVStateEntry: Identifiable, Equatable {
    let id: Int
    /// The local slot this state maps to, `nil` when this device's core
    /// cannot load it (see `StateCoreScope`) or no slot was left to assign.
    let slot: Int?
    let updatedAt: Date
    let screenshotURLString: String?
    /// Set only when the server couldn't be listed, so the screen still has
    /// a picture to show for a state it already holds locally.
    var localThumbnailData: Data? = nil
    /// This slot already holds a local file, so starting from it needs no
    /// download.
    let isLocal: Bool

    /// Startable on this device: a slot was assigned and this device's core
    /// can load it.
    var isSelectable: Bool { slot != nil }
}

struct TVSaveEntry: Identifiable, Equatable {
    let id: Int
    let updatedAt: Date
    let screenshotURLString: String?
    /// This row's content is exactly what the local battery file holds.
    let isLocal: Bool
}
