//
//  TVGameDataSection.swift
//  romm-tv
//
//  The detail screen's "Game Data": a strip of the most recent save states
//  right above Play, and the full "Save States"/"Saves" lists further down.
//

import SwiftUI

private enum TVGameDataTab: String, CaseIterable, Identifiable {
    case states = "Save States"
    case saves = "Saves"
    var id: String { rawValue }
}

/// The strip shown right above Play. Returns nothing when there is nothing
/// to resume from, so the screen's layout doesn't reserve empty space.
struct TVStateStrip: View {
    let viewModel: TVRomDetailViewModel
    @State private var previewedEntry: TVStateEntry?

    var body: some View {
        if !viewModel.stateStrip.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: RommSpacing.cardSpacing / 2) {
                    ForEach(viewModel.stateStrip) { entry in
                        Button {
                            viewModel.playFromState(entry)
                        } label: {
                            TVStateStripCard(entry: entry, isResolving: viewModel.resolvingStateId == entry.id)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("View Screenshot", systemImage: "eye") { previewedEntry = entry }
                        }
                    }
                }
            }
            .scrollClipDisabled()
            .focusSection()
            .tvStatePreview($previewedEntry)
        }
    }
}

extension View {
    /// Shared across the state strip and the full states list: a full screen
    /// look at whichever entry's context menu opened it.
    func tvStatePreview(_ entry: Binding<TVStateEntry?>) -> some View {
        fullScreenCover(item: entry) { entry in
            TVScreenshotPreview(localData: entry.localThumbnailData, remoteURLString: entry.screenshotURLString)
        }
    }
}

/// The full lists, shown further down the detail screen.
struct TVGameDataSection: View {
    let viewModel: TVRomDetailViewModel
    @State private var selectedTab: TVGameDataTab = .states
    @State private var previewedEntry: TVStateEntry?

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.contentSpacing) {
            Text("Game Data")
                .font(RommTypography.heading)

            Picker("", selection: $selectedTab) {
                ForEach(TVGameDataTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 600)

            if viewModel.isLoadingGameData {
                ProgressView()
                    .padding(.vertical, RommSpacing.contentSpacing)
            } else if viewModel.isGameDataOffline {
                Text("Offline: showing what's already on this Apple TV.")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            }

            switch selectedTab {
            case .states:
                statesList
            case .saves:
                savesList
            }
        }
        .focusSection()
        .tvStatePreview($previewedEntry)
    }

    @ViewBuilder
    private var statesList: some View {
        if viewModel.stateEntries.isEmpty, !viewModel.isLoadingGameData {
            Text("No save states yet.")
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: RommSpacing.rowSpacing) {
                ForEach(viewModel.stateEntries) { entry in
                    Button {
                        viewModel.playFromState(entry)
                    } label: {
                        TVGameDataRow(
                            localData: entry.localThumbnailData,
                            remoteURLString: entry.screenshotURLString,
                            updatedAt: entry.updatedAt,
                            isLocal: entry.isLocal,
                            isSelectable: entry.isSelectable,
                            isResolving: viewModel.resolvingStateId == entry.id
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!entry.isSelectable)
                    .contextMenu {
                        Button("View Screenshot", systemImage: "eye") { previewedEntry = entry }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var savesList: some View {
        if viewModel.saveEntries.isEmpty, !viewModel.isLoadingGameData {
            Text("No saves yet.")
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: RommSpacing.rowSpacing) {
                ForEach(viewModel.saveEntries) { entry in
                    TVGameDataRow(
                        localData: nil,
                        remoteURLString: entry.screenshotURLString,
                        updatedAt: entry.updatedAt,
                        isLocal: entry.isLocal,
                        isResolving: false
                    )
                }
            }
        }
    }
}
