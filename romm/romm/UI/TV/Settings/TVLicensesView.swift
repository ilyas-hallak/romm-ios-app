//
//  TVLicensesView.swift
//  romm-tv
//

import SwiftUI

struct TVLicensesView: View {
    var body: some View {
        TVSettingsPage(title: "Licenses") {
            // The Apple TV has no DeltaCore at all, so there's no engine
            // section here, and it ships a different set of libretro
            // cores than the iPhone, so the list is filtered accordingly.
            section(
                title: "Emulator Cores",
                entries: LicenseCatalog.emulatorCores.filter { $0.platforms != .iOS }
            )
            section(title: "Libraries", entries: LicenseCatalog.libraries)
        }
    }

    // Each entry takes focus, so Menu goes back instead of quitting the app
    // and the remote can scroll the list.
    private func section(title: String, entries: [LicenseEntry]) -> some View {
        TVSettingsSection(header: title) {
            ForEach(entries) { entry in
                TVSettingsInfoRow {
                    VStack(alignment: .leading, spacing: RommSpacing.tightSpacing) {
                        Text(entry.name)
                        Text(entry.notice)
                            .font(RommTypography.caption)
                            .foregroundStyle(.secondary)
                        Text(entry.url)
                            .font(RommTypography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
