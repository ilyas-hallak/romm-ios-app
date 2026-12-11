//
//  RomsRepositoryGetRomsByIdsTests.swift
//  rommTests
//
//  RomsRepository.getRoms(byIds:) splits a request over the server's 500 id
//  cap, in order, and maps the API client's response and errors.
//

import Testing
import Foundation
@testable import romm

@MainActor
struct RomsRepositoryGetRomsByIdsTests {

    @Test func requestsAHugeIdListAsBatchesOf500InOrder() async throws {
        let api = FakeAPIClient()
        let repository = RomsRepository(apiClient: api)
        let romIds = Array(1...1201)

        _ = try await repository.getRoms(byIds: romIds)

        #expect(api.requestedRomIdBatches.map(\.count) == [500, 500, 201])
        #expect(api.requestedRomIdBatches.flatMap { $0 } == romIds)
    }

    @Test func emptyInputMakesNoAPICall() async throws {
        let api = FakeAPIClient()
        let repository = RomsRepository(apiClient: api)

        let roms = try await repository.getRoms(byIds: [])

        #expect(roms.isEmpty)
        #expect(api.requestedRomIdBatches.isEmpty)
    }

    @Test func apiErrorBecomesRomErrorNetworkError() async throws {
        let api = FakeAPIClient()
        api.errorToThrow = FakeAPIError()
        let repository = RomsRepository(apiClient: api)

        do {
            _ = try await repository.getRoms(byIds: [1, 2, 3])
            Issue.record("expected RomError.networkError")
        } catch {
            #expect(error as? RomError == .networkError)
        }
    }
}
