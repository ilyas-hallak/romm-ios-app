//
//  FetchServerLastPlayedUseCaseTests.swift
//  rommTests
//

import Testing
import Foundation
@testable import romm

private final class StubRomsRepository: PRomsRepository, @unchecked Sendable {
    var romsToReturn: [Rom] = []
    private(set) var requestedIds: [Int]?

    func getRoms(byIds romIds: [Int]) async throws -> [Rom] {
        requestedIds = romIds
        return romsToReturn
    }

    func getRoms(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, char: String?, orderBy: String?, orderDir: String?, collectionId: Int?) async throws -> PaginatedRomsResponse {
        fatalError("not used in these tests")
    }
    func getRomsWithFilters(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, char: String?, orderBy: String?, orderDir: String?, collectionId: Int?, filters: RomFilters) async throws -> PaginatedRomsResponse {
        fatalError("not used in these tests")
    }
    func getRomDetails(id: Int) async throws -> RomDetails { fatalError("not used in these tests") }
    func toggleRomFavorite(romId: Int, isFavorite: Bool) async throws { fatalError("not used in these tests") }
    func isRomFavorite(romId: Int) async throws -> Bool { fatalError("not used in these tests") }
    func updateLastPlayed(romId: Int) async throws { fatalError("not used in these tests") }
    func searchRoms(query: String) async throws -> [Rom] { fatalError("not used in these tests") }
    func searchRomsLegacy(query: String) async throws -> [Rom] { fatalError("not used in these tests") }
    func getRecommendations(limit: Int) async throws -> [Recommendation] { fatalError("not used in these tests") }
}

struct FetchServerLastPlayedUseCaseTests {

    @Test func romsWithoutALastPlayedAreLeftOutOfTheResult() async throws {
        let repository = StubRomsRepository()
        repository.romsToReturn = [
            Rom(id: 1, name: "Has Last Played", platformId: 0, lastPlayed: Date(timeIntervalSince1970: 100)),
            Rom(id: 2, name: "No Last Played", platformId: 0, lastPlayed: nil)
        ]
        let useCase = FetchServerLastPlayedUseCase(romsRepository: repository)

        let result = try await useCase.execute(romIds: [1, 2])

        #expect(result == [1: Date(timeIntervalSince1970: 100)])
    }

    @Test func gamesOfAnotherServerAreNotAskedFor() async throws {
        let repository = StubRomsRepository()
        let useCase = FetchServerLastPlayedUseCase(romsRepository: repository)

        _ = try await useCase.execute(romIds: [-7, 20])
        #expect(repository.requestedIds == [20])
    }

    @Test func emptyInputReturnsEmptyWithoutCallingTheRepository() async throws {
        let repository = StubRomsRepository()
        let useCase = FetchServerLastPlayedUseCase(romsRepository: repository)

        let result = try await useCase.execute(romIds: [])

        #expect(result.isEmpty)
        #expect(repository.requestedIds == nil)
    }
}
