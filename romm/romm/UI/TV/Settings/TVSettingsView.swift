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
    let faceButtonPreference: PGamepadFaceButtonPreference
    let onLogOut: () -> Void
    @State private var showConfirmation = false
    @State private var swapFaceButtons: Bool

    init(accountLabel: String?, faceButtonPreference: PGamepadFaceButtonPreference, onLogOut: @escaping () -> Void) {
        self.accountLabel = accountLabel
        self.faceButtonPreference = faceButtonPreference
        self.onLogOut = onLogOut
        self._swapFaceButtons = State(initialValue: faceButtonPreference.isSwapped)
    }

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

            VStack(alignment: .leading, spacing: RommSpacing.cardSpacing) {
                Text("Controller")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)

                Toggle("Swap A/B and X/Y", isOn: $swapFaceButtons)
                    .font(RommTypography.body)
                    .tint(RommColors.accent)
                    .frame(maxWidth: 700, alignment: .leading)
                    .onChange(of: swapFaceButtons) { _, newValue in
                        faceButtonPreference.isSwapped = newValue
                    }

                // tvOS reads the pad itself outside a game, and there the
                // right face button always means Back.
                Text("Only affects games, menus use the system layout")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, RommSpacing.screenMarginHorizontal)
        .padding(.vertical, RommSpacing.screenMarginVertical)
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
