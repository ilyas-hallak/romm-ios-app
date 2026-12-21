//
//  TVCollectionsView.swift
//  romm-tv
//
//  The Collections side of the Library tab, one horizontal shelf per section.
//

import SwiftUI

struct TVCollectionsView: View {
    @State private var viewModel: TVCollectionsViewModel
    let dependencies: TVDependencies

    init(viewModel: TVCollectionsViewModel, dependencies: TVDependencies) {
        _viewModel = State(wrappedValue: viewModel)
        self.dependencies = dependencies
    }

    var body: some View {
        ScrollView {
            if viewModel.isLoading && viewModel.sections.isEmpty {
                ProgressView().padding(.top, 120)
            } else if let errorMessage = viewModel.errorMessage, viewModel.sections.isEmpty {
                Text(errorMessage).foregroundStyle(.secondary).padding(.top, 120)
            } else if viewModel.sections.isEmpty {
                emptyState
            } else {
                LazyVStack(alignment: .leading, spacing: RommSpacing.sectionSpacing) {
                    if viewModel.isOffline {
                        Label("Server not reachable, showing saved collections", systemImage: "wifi.slash")
                            .font(RommTypography.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, RommSpacing.screenMarginHorizontal)
                    }
                    ForEach(viewModel.sections) { section in
                        TVCollectionShelf(
                            title: section.title,
                            rows: section.rows,
                            dependencies: dependencies,
                            horizontalInset: RommSpacing.screenMarginHorizontal
                        )
                    }
                }
                .padding(.vertical, RommSpacing.screenMarginVertical)
            }
        }
        .background(RommColors.background.ignoresSafeArea())
        .task { await viewModel.load() }
    }

    private var emptyState: some View {
        VStack(spacing: RommSpacing.sectionSpacing / 2) {
            Image(systemName: "square.stack")
                .font(.system(size: 60))
                .foregroundStyle(.secondary)
            Text("No Collections Yet")
                .font(RommTypography.heading)
            Text("Create collections on your phone or in RomM on the web to see them here.")
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 120)
    }
}
