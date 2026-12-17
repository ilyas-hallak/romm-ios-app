//
//  TVServerAccountSettingsView.swift
//  romm-tv
//

import SwiftUI

struct TVServerAccountSettingsView: View {
    let serverURL: String?
    let username: String?
    let onLogOut: () -> Void
    @State private var showConfirmation = false

    var body: some View {
        List {
            Section {
                TVSettingsRowLabel(title: "Server", value: serverURL ?? "Not set")
                TVSettingsRowLabel(title: "User", value: username ?? "-")
            }

            Section {
                Button(role: .destructive) {
                    showConfirmation = true
                } label: {
                    TVSettingsRowLabel(title: "Sign Out", isDestructive: true)
                }
            }
        }
        .background(RommColors.background)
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
