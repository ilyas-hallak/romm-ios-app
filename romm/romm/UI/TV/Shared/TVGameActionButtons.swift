//
//  TVGameActionButtons.swift
//  romm-tv
//
//  Renders a list of `TVGameAction`s as menu buttons, used inside both a
//  `Menu` (detail screen's "…" button) and a `.contextMenu` (Downloads tab
//  card), so the two share the exact same labels and icons.
//

import SwiftUI

struct TVGameActionButtons: View {
    let actions: [TVGameAction]
    let onToggleFavourite: () -> Void
    let onRequestDelete: () -> Void

    var body: some View {
        ForEach(actions) { action in
            switch action {
            case .toggleFavourite(let isFavourite):
                Button(action: onToggleFavourite) {
                    Label(
                        isFavourite ? "Remove from Favourites" : "Add to Favourites",
                        systemImage: isFavourite ? "heart.slash" : "heart"
                    )
                }
            case .delete:
                Button(role: .destructive, action: onRequestDelete) {
                    Label("Delete from this Apple TV", systemImage: "trash")
                }
            }
        }
    }
}
