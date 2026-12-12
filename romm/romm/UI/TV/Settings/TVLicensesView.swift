//
//  TVLicensesView.swift
//  romm-tv
//

import SwiftUI

struct TVLicensesView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: RommSpacing.sectionSpacing) {
                section(title: "Emulator Engines", entries: LicenseCatalog.emulatorEngines)
                section(title: "Emulator Cores", entries: LicenseCatalog.emulatorCores)
                section(title: "Libraries", entries: LicenseCatalog.libraries)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.horizontal, RommSpacing.screenMarginHorizontal)
            .padding(.vertical, RommSpacing.screenMarginVertical)
        }
        .background(RommColors.background)
        .navigationTitle("Licenses")
    }

    private func section(title: String, entries: [LicenseEntry]) -> some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 2) {
            Text(title)
                .font(RommTypography.headline)

            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 6) {
                    Text(entry.name)
                        .font(RommTypography.body)
                    Text(entry.notice)
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                    Text(entry.url)
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
        }
    }
}
