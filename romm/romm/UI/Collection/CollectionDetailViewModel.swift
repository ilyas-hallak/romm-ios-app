//
//  CollectionDetailViewModel.swift
//  romm
//
//  Created by Ilyas Hallak on 10.08.25.
//

import Foundation
import Observation

@Observable
@MainActor
class CollectionDetailViewModel {
    private let logger = Logger.viewModel
    var viewState: RomViewState = .loading
    /// Where each letter starts in the full list.
    var charIndex: [String: Int] = [:]
    /// The letter the list was jumped to.
    var selectedChar: String?
    var currentOrderBy: String = "name"
    var currentOrderDir: String = "asc"
    var canLoadMore: Bool = false
    
    private let getRomsUseCase: GetRomsUseCase
    private var collectionId: Int
    private var currentLimit: Int = 50
    private var currentOffset: Int = 0
    /// Lets an answer that was overtaken by a newer request be told apart.
    private var latestRequest = 0
    
    enum RomViewState {
        case loading
        case loaded([Rom])
        case loadingMore([Rom])
        case empty(String)
        case error(String)
    }
    
    init(collectionId: Int, factory: PDependencyFactory = DefaultDependencyFactory.shared) {
        self.collectionId = collectionId
        self.getRomsUseCase = factory.makeGetRomsUseCase()
    }

    func dismissError() {
        viewState = .empty("")
    }
    
    func loadRoms() async {
        guard case .loading = viewState else { return }
        await reload()
    }

    func refreshRoms() async {
        if let selectedChar {
            await jump(to: selectedChar)
        } else {
            await reload()
        }
    }

    /// The server has no filter for a first letter, so this moves the list to
    /// where the letter starts. `nil` goes back to the top.
    func jump(to char: String?) async {
        guard let char else { return await reload() }
        guard let offset = charIndex[char] else { return }
        selectedChar = char
        await load(from: offset)
    }

    func loadMoreRomsIfNeeded() async {
        guard canLoadMore, case .loaded(let roms) = viewState else { return }
        viewState = .loadingMore(roms)
        await load(from: currentOffset, appendingTo: roms)
    }

    func sortRoms(orderBy: String, orderDir: String) async {
        currentOrderBy = orderBy
        currentOrderDir = orderDir
        await reload()
    }

    private func reload() async {
        selectedChar = nil
        await load(from: 0)
    }

    private func load(from offset: Int, appendingTo existingRoms: [Rom] = []) async {
        if existingRoms.isEmpty { viewState = .loading }
        latestRequest += 1
        let request = latestRequest

        do {
            let response = try await getRomsUseCase.execute(
                limit: currentLimit,
                offset: offset,
                orderBy: currentOrderBy,
                orderDir: currentOrderDir,
                collectionId: collectionId
            )
            guard request == latestRequest else { return }
            let roms = existingRoms + response.roms
            viewState = roms.isEmpty ? .empty("This collection contains no ROMs") : .loaded(roms)
            charIndex = response.charIndex
            canLoadMore = response.hasMore
            currentOffset = response.offset + response.roms.count
            prefetchCovers(for: response.roms)
            logger.info("Loaded \(response.roms.count) ROMs for collection \(collectionId)")
        } catch {
            guard request == latestRequest else { return }
            viewState = .error(error.localizedDescription)
            logger.error("Error loading collection ROMs: \(error)")
        }
    }

    private func prefetchCovers(for roms: [Rom]) {
        let urls = roms.compactMap { $0.listCoverURL }.compactMap { URL(string: $0) }
        KingfisherCacheManager.shared.preloadImages(urls: urls)
    }
}
