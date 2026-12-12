//
//  LicensesView.swift
//  romm
//
//  Created by Ilyas Hallak on 15.05.26.
//

import SwiftUI

struct LicensesView: View {
    var body: some View {
        List {
            #if !APP_STORE
            Section(header: Text("Emulator Engines")) {
                ForEach(LicenseCatalog.emulatorEngines.filter { $0.platforms != .tvOS }) { entry($0) }
            }

            // The App Store build ships no libretro cores, so it has nothing to
            // attribute here. Several cores are tvOS-only and don't apply here.
            Section(header: Text("Emulator Cores")) {
                ForEach(LicenseCatalog.emulatorCores.filter { $0.platforms != .tvOS }) { entry($0) }
            }
            #endif

            Section(header: Text("Libraries")) {
                ForEach(LicenseCatalog.libraries) { entry($0) }
            }
        }
        .navigationTitle("Licenses")
    }

    /// One attribution block. Keeping it in one place means every entry below
    /// gets the same shape, whichever build is being compiled.
    private func entry(_ entry: LicenseEntry) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(entry.name)
                .font(.headline)
            Text(entry.notice)
                .font(.footnote)
            Text(entry.url)
                .font(.footnote)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 4)
    }
}

#Preview {
    NavigationStack {
        LicensesView()
    }
}
