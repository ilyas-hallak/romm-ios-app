//
//  RommAPIClientGetRomsByIdsRequestTests.swift
//  rommTests
//
//  HTTP-level test for getRoms(byIds:): the repeated rom_ids query parameter
//  and the capped limit, read from the raw request the stub intercepted.
//

import Foundation
import Testing
@testable import romm

@MainActor
struct RommAPIClientGetRomsByIdsRequestTests {

    @Test func sendsARepeatedRomIdsParameterAndACappedLimit() async throws {
        let (client, host) = makeStubbedClient()
        URLProtocolStubRegistry.shared.setResponse(
            StubbedResponse(statusCode: 200, body: Data(#"{"items":[],"char_index":{}}"#.utf8)),
            forHost: host
        )

        _ = try await client.getRoms(byIds: [1, 2, 3])

        let recorded = try #require(URLProtocolStubRegistry.shared.recordedRequest(forHost: host))
        #expect(recorded.url.path == "/api/roms")
        #expect(recorded.queryItems.filter { $0.name == "rom_ids" }.map(\.value) == ["1", "2", "3"])
        #expect(recorded.queryItems.first { $0.name == "limit" }?.value == "3")
    }

    @Test func emptyIdsNeverHitTheNetwork() async throws {
        let (client, host) = makeStubbedClient()
        // No response stubbed: a request to this host would throw unsupportedURL.

        let page = try await client.getRoms(byIds: [])

        #expect(page.items.isEmpty)
        #expect(URLProtocolStubRegistry.shared.recordedRequest(forHost: host) == nil)
    }
}
