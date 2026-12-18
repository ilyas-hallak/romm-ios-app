//
//  TVLicensesView.swift
//  romm-tv
//

import SwiftUI

struct TVLicensesView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RommSpacing.settingsSectionSpacing) {
                // The Apple TV has no DeltaCore at all, so there's no engine
                // section here, and it ships a different set of libretro
                // cores than the iPhone, so the list is filtered accordingly.
                section(
                    title: "Emulator Cores",
                    entries: LicenseCatalog.emulatorCores.filter { $0.platforms != .iOS }
                )
                section(title: "Libraries", entries: LicenseCatalog.libraries)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, RommSpacing.screenMarginHorizontal)
            .padding(.vertical, RommSpacing.screenMarginVertical)
        }
        .background(RommColors.background)
    }

    private func section(title: String, entries: [LicenseEntry]) -> some View {
        VStack(alignment: .leading, spacing: RommSpacing.settingsGroupSpacing) {
            Text(title)
                .font(RommTypography.headline)

            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: RommSpacing.tightSpacing) {
                    Text(entry.name)
                        .font(RommTypography.body)
                    Text(entry.notice)
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                    Text(entry.url)
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, RommSpacing.tightSpacing / 2)
            }
        }
    }
}
