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

            // Each entry takes focus, so Menu goes back instead of quitting
            // the app and the remote can scroll the list.
            ForEach(entries) { entry in
                TVLicenseEntryRow(entry: entry)
            }
        }
    }
}

private struct TVLicenseEntryRow: View {
    @FocusState private var isFocused: Bool

    let entry: LicenseEntry

    var body: some View {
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
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, RommSpacing.tightSpacing / 2)
        .padding(.horizontal, RommSpacing.rowSpacing)
        .background(
            isFocused ? RommColors.accent.opacity(0.15) : Color.clear,
            in: RoundedRectangle(cornerRadius: RommRadii.card)
        )
        // The highlight reaches past the text, which stays in line with the
        // section titles.
        .padding(.horizontal, -RommSpacing.rowSpacing)
        .focusable()
        .focused($isFocused)
    }
}
