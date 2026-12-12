//
//  TVPlatformsView.swift
//  romm-tv
//
//  Grid of every platform with ROMs, each card opening that platform's game
//  list.
//

import SwiftUI

struct TVPlatformsView: View {
    @State private var viewModel: TVPlatformsViewModel
    let dependencies: TVDependencies

    private let columns = [GridItem(.adaptive(minimum: 260), spacing: RommSpacing.cardSpacing)]

    init(viewModel: TVPlatformsViewModel, dependencies: TVDependencies) {
        _viewModel = State(wrappedValue: viewModel)
        self.dependencies = dependencies
    }

    var body: some View {
        ScrollView {
            if viewModel.isLoading && viewModel.rows.isEmpty {
                LazyVGrid(columns: columns, spacing: RommSpacing.cardSpacing) {
                    ForEach(0..<6, id: \.self) { _ in
                        TVPlatformCardSkeleton()
                    }
                }
                .padding(.horizontal, RommSpacing.screenMarginHorizontal)
                .padding(.vertical, RommSpacing.screenMarginVertical)
            } else if let errorMessage = viewModel.errorMessage, viewModel.rows.isEmpty {
                Text(errorMessage).foregroundStyle(.secondary).padding(.top, 120)
            } else if viewModel.rows.isEmpty {
                emptyState
            } else {
                LazyVGrid(columns: columns, spacing: RommSpacing.cardSpacing) {
                    ForEach(viewModel.rows) { row in
                        NavigationLink {
                            TVPlatformLibraryView(
                                viewModel: TVPlatformLibraryViewModel(
                                    platform: row.platform,
                                    getRomsWithFiltersUseCase: dependencies.makeGetRomsWithFiltersUseCase(),
                                    localROMRepository: dependencies.localROMRepository
                                ),
                                dependencies: dependencies
                            )
                        } label: {
                            TVPlatformCard(row: row)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, RommSpacing.screenMarginHorizontal)
                .padding(.vertical, RommSpacing.screenMarginVertical)
            }
        }
        .background(RommColors.background)
        .navigationTitle("Platforms")
        .task { await viewModel.load() }
    }

    private var emptyState: some View {
        VStack(spacing: RommSpacing.sectionSpacing / 2) {
            Image(systemName: "gamecontroller")
                .font(.system(size: 60))
                .foregroundStyle(.secondary)
            Text("No Platforms Yet")
                .font(RommTypography.heading)
            Text("Add platforms with ROMs on the server to see them here.")
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 120)
    }
}
