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
        TVSettingsPage(title: "Server & Account") {
            TVSettingsSection {
                TVSettingsInfoRow(title: "Server", value: serverURL ?? "Not set")
                TVSettingsInfoRow(title: "User", value: username ?? "-")
            }

            TVSettingsSection {
                TVSettingsDestructiveRow(title: "Sign Out") {
                    showConfirmation = true
                }
            }
        }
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
