//
//  TVLibraryView.swift
//  romm-tv
//
//  The Library tab: a segmented switch between Platforms and Collections
//  above the chosen list. The last choice is kept across launches.
//

import SwiftUI

enum TVLibrarySection: String, CaseIterable, Identifiable {
    case platforms, collections

    var id: String { rawValue }

    var title: String {
        switch self {
        case .platforms: "Platforms"
        case .collections: "Collections"
        }
    }
}

struct TVLibraryView: View {
    let dependencies: TVDependencies

    @AppStorage("tvLibrarySection") private var section: TVLibrarySection = .platforms

    var body: some View {
        VStack(spacing: 0) {
            Picker("Library", selection: $section) {
                ForEach(TVLibrarySection.allCases) { section in
                    Text(section.title).tag(section)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 560)
            .padding(.bottom, 20)
            .focusSection()

            switch section {
            case .platforms:
                TVPlatformsView(
                    viewModel: TVPlatformsViewModel(
                        getPlatformsUseCase: dependencies.makeGetPlatformsUseCase(),
                        platformCores: dependencies.platformCores,
                        localROMRepository: dependencies.localROMRepository,
                        platformVisibilityPreference: dependencies.platformVisibilityPreference
                    ),
                    dependencies: dependencies
                )
            case .collections:
                TVCollectionsView(
                    viewModel: TVCollectionsViewModel(
                        getCollectionsUseCase: dependencies.makeGetCollectionsUseCase(),
                        getSmartCollectionsUseCase: dependencies.makeGetSmartCollectionsUseCase(),
                        localROMRepository: dependencies.localROMRepository,
                        collectionsCache: dependencies.collectionsCache,
                        coverURLResolver: dependencies.makeCoverURLResolver()
                    ),
                    dependencies: dependencies
                )
            }
        }
        .background(RommColors.background.ignoresSafeArea())
    }
}
