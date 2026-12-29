//
//  TVRomDetailTabsView.swift
//  romm-tv
//
//  The detail screen's pill tabs below the hero: Overview (description and
//  metadata), Save States (a horizontal strip of cards), Saves (a vertical
//  list) and Achievements, the last one only for games that have them.
//

import SwiftUI

enum TVRomDetailTab: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case saveStates = "Save States"
    case saves = "Saves"
    case achievements = "Achievements"
    var id: String { rawValue }
}

struct TVRomDetailTabsView: View {
    let viewModel: TVRomDetailViewModel
    @Binding var isSummaryExpanded: Bool
    @State private var selectedTab: TVRomDetailTab
    @State private var previewedEntry: TVStateEntry?

    init(viewModel: TVRomDetailViewModel, isSummaryExpanded: Binding<Bool>, initialTab: TVRomDetailTab = .overview) {
        self.viewModel = viewModel
        self._isSummaryExpanded = isSummaryExpanded
        self._selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.contentSpacing) {
            TVRomDetailTabBar(tabs: tabs, selectedTab: $selectedTab)
                .focusSection()

            if viewModel.isLoadingGameData, showsGameData {
                ProgressView()
                    .padding(.vertical, RommSpacing.contentSpacing)
            } else if viewModel.isGameDataOffline, showsGameData {
                Text("Offline: showing what's already on this Apple TV.")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            }

            switch selectedTab {
            case .overview:
                overviewTab
            case .saveStates:
                saveStatesTab
            case .saves:
                savesTab
            case .achievements:
                if let achievements = viewModel.achievements {
                    TVAchievementsTab(achievements: achievements)
                }
            }
        }
        .tvStatePreview($previewedEntry)
    }

    private var tabs: [TVRomDetailTab] {
        TVRomDetailTab.allCases.filter { $0 != .achievements || viewModel.achievements != nil }
    }

    private var showsGameData: Bool { selectedTab == .saveStates || selectedTab == .saves }

    private var overviewTab: some View {
        VStack(alignment: .leading, spacing: RommSpacing.contentSpacing) {
            if let summary = viewModel.details?.summary, !summary.isEmpty {
                TVRomSummaryText(summary: summary, isExpanded: $isSummaryExpanded)
            }
            TVRomMetadataSection(rom: viewModel.selectedRom, details: viewModel.details)
        }
        .focusSection()
    }

    @ViewBuilder
    private var saveStatesTab: some View {
        if viewModel.stateEntries.isEmpty, !viewModel.isLoadingGameData {
            Text("No save states yet.")
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: RommSpacing.cardSpacing / 2) {
                    ForEach(viewModel.stateEntries) { entry in
                        Button {
                            viewModel.playFromState(entry)
                        } label: {
                            TVStateStripCard(entry: entry, isResolving: viewModel.resolvingStateId == entry.id)
                        }
                        .buttonStyle(.plain)
                        .disabled(!entry.isSelectable)
                        .contextMenu {
                            Button("View Screenshot", systemImage: "eye") { previewedEntry = entry }
                        }
                    }
                }
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }

    @ViewBuilder
    private var savesTab: some View {
        if viewModel.saveEntries.isEmpty, !viewModel.isLoadingGameData {
            Text("No saves yet.")
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: RommSpacing.rowSpacing) {
                ForEach(viewModel.saveEntries) { entry in
                    TVGameDataRow(remoteURLString: entry.screenshotURLString, updatedAt: entry.updatedAt, isLocal: entry.isLocal)
                }
            }
            .focusSection()
        }
    }
}

extension View {
    /// Shared by the Save States tab's cards: a full screen look at
    /// whichever entry's context menu opened it.
    func tvStatePreview(_ entry: Binding<TVStateEntry?>) -> some View {
        fullScreenCover(item: entry) { entry in
            TVScreenshotPreview(localData: entry.localThumbnailData, remoteURLString: entry.screenshotURLString)
        }
    }
}

/// Pill-style tab bar: one focusable capsule per tab, highlighted when
/// selected or focused.
private struct TVRomDetailTabBar: View {
    let tabs: [TVRomDetailTab]
    @Binding var selectedTab: TVRomDetailTab

    var body: some View {
        HStack(spacing: RommSpacing.rowSpacing) {
            ForEach(tabs) { tab in
                TVRomDetailTabPill(tab: tab, isSelected: tab == selectedTab) {
                    selectedTab = tab
                }
            }
        }
    }
}

private struct TVRomDetailTabPill: View {
    let tab: TVRomDetailTab
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(tab.rawValue, action: action)
            .buttonStyle(TVRomDetailTabStyle(isSelected: isSelected))
    }
}

/// A style of its own, because `.plain` puts tvOS's white focus platter behind
/// the grey text and over the neighbouring tab.
private struct TVRomDetailTabStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(RommTypography.body)
            .fontWeight(isSelected ? .semibold : .regular)
            .padding(.horizontal, RommSpacing.contentSpacing)
            .padding(.vertical, RommSpacing.rowSpacing)
            .foregroundStyle(isSelected || isFocused ? .white : .secondary)
            .background(fill, in: Capsule())
            .overlay(Capsule().stroke(.white, lineWidth: isFocused ? 3 : 0))
            .scaleEffect(isFocused ? 1.05 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: isFocused)
    }

    private var fill: Color {
        if isFocused { return RommColors.accent }
        return isSelected ? RommColors.accent.opacity(0.6) : .white.opacity(0.08)
    }
}

/// The expandable summary, its own view so `isFocused` reads this button's
/// focus rather than the whole screen's. The highlight's own padding is
/// offset back out so the text still lines up with the metadata below it.
private struct TVRomSummaryText: View {
    @Environment(\.isFocused) private var isFocused

    let summary: String
    @Binding var isExpanded: Bool

    var body: some View {
        Button {
            isExpanded.toggle()
        } label: {
            Text(summary)
                .font(RommTypography.body)
                .multilineTextAlignment(.leading)
                .lineLimit(isExpanded ? nil : 3)
                .frame(maxWidth: 900, alignment: .leading)
                .padding(.horizontal, RommSpacing.rowSpacing)
                .padding(.vertical, RommSpacing.tightSpacing)
                .background(
                    isFocused ? RommColors.accent.opacity(0.15) : Color.clear,
                    in: RoundedRectangle(cornerRadius: RommRadii.card)
                )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -RommSpacing.rowSpacing)
    }
}
