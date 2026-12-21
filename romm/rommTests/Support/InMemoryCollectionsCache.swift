//
//  InMemoryCollectionsCache.swift
//  rommTests
//

import Foundation
@testable import romm

final class InMemoryCollectionsCache: PCollectionsCacheRepository {
    var storedSnapshot: CollectionsSnapshot?
    var storedRoms: [String: [CachedCollectionRom]] = [:]

    func snapshot() -> CollectionsSnapshot? { storedSnapshot }
    func saveSnapshot(_ snapshot: CollectionsSnapshot) { storedSnapshot = snapshot }
    func roms(forCollectionKey key: String) -> [CachedCollectionRom]? { storedRoms[key] }
    func saveRoms(_ roms: [CachedCollectionRom], forCollectionKey key: String) { storedRoms[key] = roms }
}
