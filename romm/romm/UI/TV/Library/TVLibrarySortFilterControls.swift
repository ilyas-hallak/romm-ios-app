//
//  TVLibrarySortFilterControls.swift
//  romm-tv
//
//  Sort and filter menu for the platform library header (#336). Two focusable
//  `Menu`s, same pattern as the picker in TVSettingsView, so the remote and the
//  phone pad can both drive them.
//

import SwiftUI

struct TVLibrarySortFilterControls: View {
    let sortOption: TVLibrarySortOption
    let filterOptions: TVLibraryFilterOptions
    let onSortChanged: (TVLibrarySortOption) -> Void
    let onFilterChanged: (TVLibraryFilterOptions) -> Void

    var body: some View {
        HStack(spacing: RommSpacing.cardSpacing / 2) {
            Menu {
                Picker("Sort", selection: sortBinding) {
                    ForEach(TVLibrarySortOption.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
            } label: {
                label(title: "Sort", value: sortOption.title)
            }

            Menu {
                Toggle("On This Apple TV", isOn: downloadedOnlyBinding)
                Toggle("Favourites", isOn: favouritesOnlyBinding)
            } label: {
                label(title: "Filter", value: filterSummary)
            }
        }
    }

    private var filterSummary: String {
        switch (filterOptions.downloadedOnly, filterOptions.favouritesOnly) {
        case (true, true): return "On This Apple TV, Favourites"
        case (true, false): return "On This Apple TV"
        case (false, true): return "Favourites"
        case (false, false): return "All"
        }
    }

    private func label(title: String, value: String) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .font(RommTypography.body)
            Text(value)
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
        }
    }

    private var sortBinding: Binding<TVLibrarySortOption> {
        Binding(get: { sortOption }, set: onSortChanged)
    }

    private var downloadedOnlyBinding: Binding<Bool> {
        Binding(
            get: { filterOptions.downloadedOnly },
            set: { newValue in
                var updated = filterOptions
                updated.downloadedOnly = newValue
                onFilterChanged(updated)
            }
        )
    }

    private var favouritesOnlyBinding: Binding<Bool> {
        Binding(
            get: { filterOptions.favouritesOnly },
            set: { newValue in
                var updated = filterOptions
                updated.favouritesOnly = newValue
                onFilterChanged(updated)
            }
        )
    }
}
