//
//  TVPlatformCoverStoreTests.swift
//  rommTests
//
//  Covers TVPlatformCoverStore: covers are read from the ROMs response,
//  cached per platform, and concurrent lookups for the same platform
//  collapse into a single request.
//

import Testing
import Foundation
@testable import romm

@MainActor
struct TVPlatformCoverStoreTests {

    @Test func coversComeFromTheRomsResponse() async {
        let repository = FakeCoverRomsRepository()
        repository.roms = [
            Rom(id: 1, name: "A", platformId: 1, coverURLSmall: "https://example.com/a.jpg"),
            Rom(id: 2, name: "B", platformId: 1, coverURLSmall: "https://example.com/b.jpg")
        ]
        let store = TVPlatformCoverStore(getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository))

        let covers = await store.covers(forPlatformId: 1)

        #expect(covers == ["https://example.com/a.jpg", "https://example.com/b.jpg"])
    }

    @Test func aSecondLookupForTheSamePlatformDoesNotRequestAgain() async {
        let repository = FakeCoverRomsRepository()
        repository.roms = [Rom(id: 1, name: "A", platformId: 1, coverURLSmall: "https://example.com/a.jpg")]
        let store = TVPlatformCoverStore(getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository))

        _ = await store.covers(forPlatformId: 1)
        _ = await store.covers(forPlatformId: 1)

        #expect(repository.requestedPlatformIds == [1])
    }

    @Test func concurrentLookupsForTheSamePlatformShareOneRequest() async {
        let repository = FakeCoverRomsRepository()
        repository.roms = [Rom(id: 1, name: "A", platformId: 1, coverURLSmall: "https://example.com/a.jpg")]
        let gate = RequestGate()
        repository.gate = gate
        let store = TVPlatformCoverStore(getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository))

        async let first = store.covers(forPlatformId: 1)
        async let second = store.covers(forPlatformId: 1)

        await gate.waitUntilBlocked()
        await gate.open()
        let results = await (first, second)

        #expect(results.0 == ["https://example.com/a.jpg"])
        #expect(results.1 == ["https://example.com/a.jpg"])
        #expect(repository.requestedPlatformIds == [1])
    }

    @Test func aFailingRequestReturnsNoCovers() async {
        let repository = FakeCoverRomsRepository()
        repository.errorToThrow = FakeCoverError()
        let store = TVPlatformCoverStore(getRomsWithFiltersUseCase: GetRomsWithFiltersUseCase(romsRepository: repository))

        let covers = await store.covers(forPlatformId: 1)

        #expect(covers.isEmpty)
    }
}

// MARK: - Test doubles

private struct FakeCoverError: Error {}

/// Lets a test suspend a repository call until it has observed the caller block on it, to
/// exercise two concurrent lookups racing for the same in-flight request.
private actor RequestGate {
    private var blockedContinuation: CheckedContinuation<Void, Never>?
    private var openContinuation: CheckedContinuation<Void, Never>?
    private var isBlocked = false
    private var isOpened = false

    func waitToBeOpened() async {
        if isOpened { return }
        await withCheckedContinuation { continuation in
            openContinuation = continuation
            isBlocked = true
            blockedContinuation?.resume()
            blockedContinuation = nil
        }
    }

    func waitUntilBlocked() async {
        if isBlocked { return }
        await withCheckedContinuation { continuation in
            blockedContinuation = continuation
        }
    }

    func open() {
        isOpened = true
        openContinuation?.resume()
        openContinuation = nil
    }
}

private final class FakeCoverRomsRepository: PRomsRepository, @unchecked Sendable {
    var roms: [Rom] = []
    var errorToThrow: Error?
    var gate: RequestGate?
    private(set) var requestedPlatformIds: [Int] = []

    func getRomsWithFilters(
        platformId: Int?,
        searchTerm: String?,
        limit: Int,
        offset: Int,
        char: String?,
        orderBy: String?,
        orderDir: String?,
        collectionId: Int?,
        filters: RomFilters
    ) async throws -> PaginatedRomsResponse {
        if let platformId {
            requestedPlatformIds.append(platformId)
        }
        if let gate {
            await gate.waitToBeOpened()
        }
        if let errorToThrow {
            throw errorToThrow
        }
        return PaginatedRomsResponse(roms: roms, total: roms.count, limit: limit, offset: offset)
    }

    func getRoms(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, char: String?, orderBy: String?, orderDir: String?, collectionId: Int?) async throws -> PaginatedRomsResponse {
        fatalError("not used in these tests")
    }
    func getRomDetails(id: Int) async throws -> RomDetails { fatalError("not used in these tests") }
    func getRoms(byIds romIds: [Int]) async throws -> [Rom] { fatalError("not used in these tests") }
    func toggleRomFavorite(romId: Int, isFavorite: Bool) async throws { fatalError("not used in these tests") }
    func isRomFavorite(romId: Int) async throws -> Bool { fatalError("not used in these tests") }
    func updateLastPlayed(romId: Int) async throws { fatalError("not used in these tests") }
    func searchRoms(query: String) async throws -> [Rom] { fatalError("not used in these tests") }
    func searchRomsLegacy(query: String) async throws -> [Rom] { fatalError("not used in these tests") }
    func getRecommendations(limit: Int) async throws -> [Recommendation] { fatalError("not used in these tests") }
}
