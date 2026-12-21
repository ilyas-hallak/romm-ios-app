//
//  TVCollectionShelf.swift
//  romm-tv
//
//  A titled horizontal row of collection cards, shared by the Library tab
//  and Home. Each card opens the collection in the library grid.
//

import SwiftUI

struct TVCollectionShelf: View {
    let title: String
    let rows: [TVCollectionRow]
    let dependencies: TVDependencies
    /// The Library tab scrolls edge to edge and insets the row itself, Home pads its whole stack.
    var horizontalInset: CGFloat = 0

    static let cardWidth: CGFloat = 400

    var body: some View {
        VStack(alignment: .leading, spacing: RommSpacing.cardSpacing / 2) {
            Text(title)
                .font(RommTypography.heading)
                .padding(.horizontal, horizontalInset)

            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: RommSpacing.cardSpacing) {
                    ForEach(rows) { row in
                        TVCollectionCard(row: row) {
                            TVLibraryGridView(
                                viewModel: TVLibraryGridViewModel(
                                    source: .collection(row),
                                    getRomsWithFiltersUseCase: dependencies.makeGetRomsWithFiltersUseCase(),
                                    localROMRepository: dependencies.localROMRepository,
                                    collectionsCache: dependencies.collectionsCache
                                ),
                                dependencies: dependencies
                            )
                        }
                        .frame(width: Self.cardWidth)
                    }
                }
                .padding(.horizontal, horizontalInset)
                .padding(.vertical, 20)
            }
            .scrollClipDisabled()
        }
        .focusSection()
    }
}
