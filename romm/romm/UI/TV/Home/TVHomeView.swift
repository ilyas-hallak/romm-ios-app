//
//  TVHomeView.swift
//  romm-tv
//
//  Every platform that has ROMs, as a cover grid, platforms with a tvOS core
//  listed first.
//

import SwiftUI

struct TVHomeView: View {
    @State private var viewModel: TVHomeViewModel
    let dependencies: TVDependencies
    let onLogOut: () -> Void

    private let columns = [GridItem(.adaptive(minimum: 260), spacing: 48)]

    init(viewModel: TVHomeViewModel, dependencies: TVDependencies, onLogOut: @escaping () -> Void) {
        _viewModel = State(wrappedValue: viewModel)
        self.dependencies = dependencies
        self.onLogOut = onLogOut
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if viewModel.isLoading && viewModel.rows.isEmpty {
                    ProgressView().padding(.top, 120)
                } else if let errorMessage = viewModel.errorMessage, viewModel.rows.isEmpty {
                    Text(errorMessage).foregroundStyle(.secondary).padding(.top, 120)
                } else {
                    LazyVGrid(columns: columns, spacing: 48) {
                        ForEach(viewModel.rows) { row in
                            NavigationLink {
                                TVPlatformLibraryView(
                                    viewModel: TVPlatformLibraryViewModel(
                                        platform: row.platform,
                                        getRomsWithFiltersUseCase: dependencies.makeGetRomsWithFiltersUseCase()
                                    ),
                                    dependencies: dependencies
                                )
                            } label: {
                                TVPlatformCard(row: row)
                            }
                            .buttonStyle(.card)
                        }
                    }
                    .padding(80)
                }
            }
            .navigationTitle("RomM")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink("Settings") {
                        TVSettingsView(onLogOut: onLogOut)
                    }
                }
            }
        }
        .task { await viewModel.load() }
    }
}

private struct TVPlatformCard: View {
    let row: TVPlatformRow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.gray.opacity(0.2))
                .frame(height: 160)
                .overlay(
                    platformIcon
                        .padding(24)
                )
                .opacity(row.hasCore ? 1 : 0.4)
            Text(row.platform.displayName)
                .font(.headline)
                .lineLimit(1)
        }
    }

    @ViewBuilder
    private var platformIcon: some View {
        if PlatformIcon.hasIcon(for: row.platform.slug) {
            Image(PlatformIcon.assetName(for: row.platform.slug))
                .resizable()
                .scaledToFit()
        } else {
            Image(systemName: row.hasCore ? "gamecontroller.fill" : "gamecontroller")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
        }
    }
}
