//
//  FileCollectionsCacheRepositoryTests.swift
//  rommTests
//
//  The collections cache survives a new repository instance, keeps servers
//  apart and stays empty while no server is set up.
//

import Testing
import Foundation
@testable import romm

struct FileCollectionsCacheRepositoryTests {

    private let baseURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("FileCollectionsCacheRepositoryTests-\(UUID().uuidString)")

    @Test func snapshotAndRomsSurviveANewInstance() {
        let snapshot = CollectionsSnapshot(
            collections: [.fixture(id: 1, name: "Couch", romIds: [1, 2])],
            smartCollections: [.fixture(id: 1, name: "Unplayed", romIds: [3], isSmart: true)]
        )
        let rom = CachedCollectionRom(rom: Rom(id: 2, name: "Worm!", platformId: 4, platformSlug: "atari7800"))
        let writer = FileCollectionsCacheRepository(baseURL: baseURL, serverURL: { "https://romm.example" })

        writer.saveSnapshot(snapshot)
        writer.saveRoms([rom], forCollectionKey: "user-1")

        let reader = FileCollectionsCacheRepository(baseURL: baseURL, serverURL: { "https://romm.example" })
        #expect(reader.snapshot() == snapshot)
        #expect(reader.roms(forCollectionKey: "user-1") == [rom])
        #expect(reader.roms(forCollectionKey: "user-2") == nil)
    }

    @Test func anotherServerDoesNotSeeTheCache() {
        let snapshot = CollectionsSnapshot(collections: [.fixture(id: 1, name: "Couch", romIds: [1])], smartCollections: [])
        FileCollectionsCacheRepository(baseURL: baseURL, serverURL: { "https://romm.example" }).saveSnapshot(snapshot)

        let other = FileCollectionsCacheRepository(baseURL: baseURL, serverURL: { "https://other.example" })

        #expect(other.snapshot() == nil)
    }

    @Test func nothingIsCachedWithoutAServer() {
        let repository = FileCollectionsCacheRepository(baseURL: baseURL, serverURL: { nil })

        repository.saveSnapshot(CollectionsSnapshot(collections: [], smartCollections: []))

        #expect(repository.snapshot() == nil)
    }
}
