//
//  FakeCollectionsRepository.swift
//  rommTests
//

import Foundation
@testable import romm

final class FakeCollectionsRepository: PCollectionsRepository {
    var collections: [Collection] = []
    var smartCollections: [Collection] = []
    var collectionsError: Error?
    var updateError: Error?
    private(set) var updatedRomIds: [Int: [Int]] = [:]
    var smartError: Error?

    func getCollections(limit: Int?, offset: Int?) async throws -> [Collection] {
        if let collectionsError { throw collectionsError }
        return collections
    }

    func getSmartCollections() async throws -> [Collection] {
        if let smartError { throw smartError }
        return smartCollections
    }

    func getVirtualCollections(type: String, limit: Int?) async throws -> [VirtualCollection] { [] }
    func getCollection(id: Int) async throws -> Collection { fatalError("not used in these tests") }
    func getVirtualCollection(id: String) async throws -> VirtualCollection { fatalError("not used in these tests") }
    func createCollection(data: CreateCollectionData) async throws -> Collection { fatalError("not used in these tests") }
    func updateCollection(id: Int, name: String, description: String, isPublic: Bool, romIds: [Int]) async throws -> Collection {
        if let updateError { throw updateError }
        updatedRomIds[id] = romIds.sorted()
        return .fixture(id: id, name: name, romIds: Set(romIds))
    }
    func deleteCollection(id: Int) async throws {}
}
