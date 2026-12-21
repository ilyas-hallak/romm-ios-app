//
//  TVCollectionMembership.swift
//  romm
//
//  Which of the user's collections hold one game, and adding or removing
//  it, for the "Add to Collection" entry in the detail screen's "…" menu.
//  Creating or renaming collections stays on the iPhone and the web.
//

import Foundation
import Observation

@Observable
@MainActor
final class TVCollectionMembership {
    /// Collections the game can be put into: the user's own ones. Smart collections follow
    /// their rules, and Favourites has its own button on the detail screen.
    private(set) var collections: [Collection] = []
    private(set) var errorMessage: String?
    private(set) var updatingCollectionId: Int?

    let romId: Int
    private let getCollectionsUseCase: GetCollectionsUseCase
    private let updateCollectionUseCase: UpdateCollectionUseCase

    init(romId: Int, getCollectionsUseCase: GetCollectionsUseCase, updateCollectionUseCase: UpdateCollectionUseCase) {
        self.romId = romId
        self.getCollectionsUseCase = getCollectionsUseCase
        self.updateCollectionUseCase = updateCollectionUseCase
    }

    func load() async {
        // Without a server the entry simply stays hidden.
        let all = (try? await getCollectionsUseCase.execute()) ?? []
        collections = all
            .filter { !$0.isSmart && !$0.isVirtual && !$0.isFavorite }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func contains(_ collection: Collection) -> Bool {
        collection.romIds.contains(romId)
    }

    func toggle(_ collection: Collection) async {
        guard updatingCollectionId == nil else { return }
        updatingCollectionId = collection.id
        errorMessage = nil
        do {
            let updated = contains(collection)
                ? try await updateCollectionUseCase.removeRomFromCollection(
                    collectionId: collection.id, romId: romId, currentCollection: collection
                )
                : try await updateCollectionUseCase.addRomToCollection(
                    collectionId: collection.id, romId: romId, currentCollection: collection
                )
            if let index = collections.firstIndex(where: { $0.id == updated.id }) {
                collections[index] = updated
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        updatingCollectionId = nil
    }
}
