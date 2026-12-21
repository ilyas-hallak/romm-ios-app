//
//  TVCollectionsViewModel.swift
//  romm
//
//  The Collections side of the Library tab: the user's own collections,
//  then the smart ones when the server has any. Without a server it falls
//  back to what was cached on the last load.
//

import Foundation
import Observation

@Observable
@MainActor
final class TVCollectionsViewModel {
    private(set) var sections: [TVCollectionSection] = []
    private(set) var isLoading = true
    private(set) var errorMessage: String?
    /// The sections come from the cache because the server is not reachable.
    private(set) var isOffline = false

    private let getCollectionsUseCase: GetCollectionsUseCase
    private let getSmartCollectionsUseCase: GetSmartCollectionsUseCase
    private let localROMRepository: PLocalROMRepository
    private let collectionsCache: PCollectionsCacheRepository
    private let coverURLResolver: CoverURLResolver

    init(
        getCollectionsUseCase: GetCollectionsUseCase,
        getSmartCollectionsUseCase: GetSmartCollectionsUseCase,
        localROMRepository: PLocalROMRepository,
        collectionsCache: PCollectionsCacheRepository,
        coverURLResolver: CoverURLResolver
    ) {
        self.getCollectionsUseCase = getCollectionsUseCase
        self.getSmartCollectionsUseCase = getSmartCollectionsUseCase
        self.localROMRepository = localROMRepository
        self.collectionsCache = collectionsCache
        self.coverURLResolver = coverURLResolver
    }

    func load() async {
        isLoading = sections.isEmpty
        errorMessage = nil
        do {
            let collections = try await getCollectionsUseCase.execute()
            // Servers before smart collections answer 404, that must not hide the user's own.
            let smartCollections = (try? await getSmartCollectionsUseCase.execute()) ?? []
            let snapshot = CollectionsSnapshot(collections: collections, smartCollections: smartCollections)
            collectionsCache.saveSnapshot(snapshot)
            show(snapshot)
            isOffline = false
        } catch {
            if let cached = collectionsCache.snapshot() {
                show(cached)
                isOffline = true
            } else {
                errorMessage = error.localizedDescription
            }
        }
        isLoading = false
    }

    private func show(_ snapshot: CollectionsSnapshot) {
        sections = Self.sections(
            collections: snapshot.collections,
            smartCollections: snapshot.smartCollections,
            downloadedRomIds: downloadedRomIds(),
            resolver: coverURLResolver
        )
    }

    static func sections(
        collections: [Collection],
        smartCollections: [Collection],
        downloadedRomIds: Set<Int>,
        resolver: CoverURLResolver
    ) -> [TVCollectionSection] {
        let own = TVCollectionRow.rows(from: collections, downloadedRomIds: downloadedRomIds, resolver: resolver)
        let smart = TVCollectionRow.rows(from: smartCollections, downloadedRomIds: downloadedRomIds, resolver: resolver)

        return [("Your Collections", own), ("Smart Collections", smart)]
            .filter { !$0.1.isEmpty }
            .map { TVCollectionSection(title: $0.0, rows: $0.1) }
    }

    private func downloadedRomIds() -> Set<Int> {
        Set((try? localROMRepository.getAllDownloadedROMs().map(\.id)) ?? [])
    }
}
