//
//  TVSettingsView.swift
//  romm-tv
//
//  Just sign-out for now: nothing else from the iPhone settings screen
//  applies without emulation, controllers or sync.
//

import SwiftUI

struct TVSettingsView: View {
    let onLogOut: () -> Void
    @State private var showConfirmation = false

    var body: some View {
        VStack(spacing: 32) {
            Button("Sign Out", role: .destructive) { showConfirmation = true }
                .buttonStyle(.bordered)
        }
        .padding(80)
        .navigationTitle("Settings")
        .confirmationDialog(
            "Sign out of this RomM server?",
            isPresented: $showConfirmation,
            titleVisibility: .visible
        ) {
            Button("Sign Out", role: .destructive) { onLogOut() }
            Button("Cancel", role: .cancel) {}
        }
    }
}
