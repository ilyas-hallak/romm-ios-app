//
//  TVCollectionsViewModel.swift
//  romm
//
//  The Collections side of the Library tab: the user's own collections,
//  then the smart ones when the server has any.
//

import Foundation
import Observation

@Observable
@MainActor
final class TVCollectionsViewModel {
    private(set) var sections: [TVCollectionSection] = []
    private(set) var isLoading = true
    private(set) var errorMessage: String?

    private let getCollectionsUseCase: GetCollectionsUseCase
    private let getSmartCollectionsUseCase: GetSmartCollectionsUseCase
    private let localROMRepository: PLocalROMRepository
    private let coverURLResolver: CoverURLResolver

    init(
        getCollectionsUseCase: GetCollectionsUseCase,
        getSmartCollectionsUseCase: GetSmartCollectionsUseCase,
        localROMRepository: PLocalROMRepository,
        coverURLResolver: CoverURLResolver
    ) {
        self.getCollectionsUseCase = getCollectionsUseCase
        self.getSmartCollectionsUseCase = getSmartCollectionsUseCase
        self.localROMRepository = localROMRepository
        self.coverURLResolver = coverURLResolver
    }

    func load() async {
        isLoading = sections.isEmpty
        errorMessage = nil
        do {
            let collections = try await getCollectionsUseCase.execute()
            // Servers before smart collections answer 404, that must not hide the user's own.
            let smartCollections = (try? await getSmartCollectionsUseCase.execute()) ?? []
            sections = Self.sections(
                collections: collections,
                smartCollections: smartCollections,
                downloadedRomIds: downloadedRomIds(),
                resolver: coverURLResolver
            )
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    static func sections(
        collections: [Collection],
        smartCollections: [Collection],
        downloadedRomIds: Set<Int>,
        resolver: CoverURLResolver
    ) -> [TVCollectionSection] {
        let own = collections
            .filter { $0.romCount > 0 }
            .sorted { ($0.isFavorite ? 0 : 1, $0.name) < ($1.isFavorite ? 0 : 1, $1.name) }
        let smart = smartCollections
            .filter { $0.romCount > 0 }
            .sorted { $0.name < $1.name }

        return [("Your Collections", own), ("Smart Collections", smart)]
            .filter { !$0.1.isEmpty }
            .map { title, collections in
                TVCollectionSection(
                    title: title,
                    rows: collections.map {
                        TVCollectionRow(collection: $0, downloadedRomIds: downloadedRomIds, resolver: resolver)
                    }
                )
            }
    }

    private func downloadedRomIds() -> Set<Int> {
        Set((try? localROMRepository.getAllDownloadedROMs().map(\.id)) ?? [])
    }
}
