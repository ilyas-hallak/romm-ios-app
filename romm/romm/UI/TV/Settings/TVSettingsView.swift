//
//  TVSettingsView.swift
//  romm-tv
//
//  Just sign-out for now: nothing else from the iPhone settings screen
//  applies without emulation, controllers or sync.
//

import SwiftUI

struct TVSettingsView: View {
    let accountLabel: String?
    let onLogOut: () -> Void
    @State private var showConfirmation = false

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.sectionSpacing) {
            VStack(alignment: .leading, spacing: RommSpacing.cardSpacing) {
                Text("Account")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)

                if let accountLabel {
                    Label(accountLabel, systemImage: "person.circle.fill")
                        .font(RommTypography.body)
                }

                Button("Sign Out", role: .destructive) { showConfirmation = true }
                    .buttonStyle(.bordered)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, RommSpacing.screenMarginHorizontal)
        .padding(.vertical, RommSpacing.screenMarginVertical)
        .background(RommColors.background)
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
