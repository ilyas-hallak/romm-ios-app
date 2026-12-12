//
//  RommAPIClientSnapshotsRequestTests.swift
//  rommTests
//
//  HTTP-level tests for the snapshot-sync endpoints: the channels query and
//  how `pushSnapshot` turns a 409 into a `.branched` result (or rethrows it
//  when the body isn't a branch conflict at all).
//

import Foundation
import Testing
@testable import romm

@MainActor
struct RommAPIClientSnapshotsRequestTests {

    private static let minimalSnapshotResponse = Data("""
    {
      "id": 9,
      "kind": "channel",
      "channel_id": "chan-1",
      "created_at": "2026-01-15T10:30:00Z",
      "states": {}
    }
    """.utf8)

    private static let branchConflictResponse = Data("""
    {
      "current": {
        "id": 8,
        "kind": "channel",
        "channel_id": "chan-1",
        "created_at": "2026-01-14T10:30:00Z",
        "states": {}
      },
      "branch": {
        "id": 10,
        "kind": "branch",
        "channel_id": null,
        "created_at": "2026-01-15T10:31:00Z",
        "states": {}
      },
      "reason": "stale_expected_current_id"
    }
    """.utf8)

    private static let hardcoreDowngradeResponse = Data("""
    {"hardcore_downgrade": true}
    """.utf8)

    private func makeManifest() -> SnapshotManifest {
        SnapshotManifest(
            romFileId: 42,
            channelId: "chan-1",
            label: nil,
            expectedCurrentId: 8,
            parentSnapshotId: 8,
            emulator: "mgba",
            states: ["mgba": ["slot0": "abc123"]]
        )
    }

    private func makeParts() -> [SnapshotStatePart] {
        [SnapshotStatePart(core: "mgba", slot: "slot0", data: Data([0x01, 0x02]), screenshot: nil)]
    }

    // MARK: - getSaveChannels

    @Test func getSaveChannelsQueriesEveryRomFileIdAndTheDeviceId() async throws {
        let (client, host) = makeStubbedClient()
        URLProtocolStubRegistry.shared.setResponse(
            StubbedResponse(statusCode: 200, body: Data("[]".utf8)),
            forHost: host
        )

        _ = try await client.getSaveChannels(romFileIds: [1, 2], deviceId: "device-abc")

        let recorded = try #require(URLProtocolStubRegistry.shared.recordedRequest(forHost: host))
        #expect(recorded.httpMethod == "GET")
        #expect(recorded.url.path == "/api/channels")
        let query = recorded.queryItems
        #expect(query.filter { $0.name == "rom_file_id" }.map(\.value) == ["1", "2"])
        #expect(query.contains(URLQueryItem(name: "device_id", value: "device-abc")))
    }

    @Test func getSaveChannelsOmitsDeviceIdWhenNil() async throws {
        let (client, host) = makeStubbedClient()
        URLProtocolStubRegistry.shared.setResponse(
            StubbedResponse(statusCode: 200, body: Data("[]".utf8)),
            forHost: host
        )

        _ = try await client.getSaveChannels(romFileIds: [1], deviceId: nil)

        let recorded = try #require(URLProtocolStubRegistry.shared.recordedRequest(forHost: host))
        #expect(!recorded.queryItems.contains { $0.name == "device_id" })
    }

    // MARK: - pushSnapshot: manifest on the wire

    @Test func pushSnapshotSendsTheManifestAsAPlainFormFieldAndTheStateAsAFilePart() async throws {
        let (client, host) = makeStubbedClient()
        URLProtocolStubRegistry.shared.setResponse(
            StubbedResponse(statusCode: 200, body: Self.minimalSnapshotResponse),
            forHost: host
        )

        _ = try await client.pushSnapshot(manifest: makeManifest(), parts: makeParts(), deviceId: "device-abc")

        let recorded = try #require(URLProtocolStubRegistry.shared.recordedRequest(forHost: host))
        #expect(recorded.httpMethod == "POST")
        #expect(recorded.url.path == "/api/snapshots")
        #expect(recorded.queryItems.contains(URLQueryItem(name: "device_id", value: "device-abc")))

        let body = try #require(recorded.body)
        let bodyString = try #require(String(data: body, encoding: .utf8))
        #expect(bodyString.contains("name=\"manifest\""))
        #expect(bodyString.contains("\"rom_file_id\":42"))
        #expect(bodyString.contains("name=\"state:mgba:slot0\"; filename=\"slot0.state\""))
        #expect(!bodyString.contains("\"save\""))
    }

    // MARK: - pushSnapshot: 200/201 success

    @Test func pushSnapshotReturnsStoredOnSuccess() async throws {
        let (client, host) = makeStubbedClient()
        URLProtocolStubRegistry.shared.setResponse(
            StubbedResponse(statusCode: 201, body: Self.minimalSnapshotResponse),
            forHost: host
        )

        let result = try await client.pushSnapshot(manifest: makeManifest(), parts: makeParts(), deviceId: "device-abc")

        guard case .stored(let snapshot) = result else {
            Issue.record("expected .stored, got \(result)")
            return
        }
        #expect(snapshot.id == 9)
    }

    // MARK: - pushSnapshot: 409 branch conflict

    @Test func pushSnapshotMapsABranchConflictTo409ToBranched() async throws {
        let (client, host) = makeStubbedClient()
        URLProtocolStubRegistry.shared.setResponse(
            StubbedResponse(statusCode: 409, body: Self.branchConflictResponse),
            forHost: host
        )

        let result = try await client.pushSnapshot(manifest: makeManifest(), parts: makeParts(), deviceId: "device-abc")

        guard case .branched(let current, let branch) = result else {
            Issue.record("expected .branched, got \(result)")
            return
        }
        #expect(current?.id == 8)
        #expect(branch.id == 10)
        #expect(branch.kind == "branch")
    }

    // MARK: - pushSnapshot: 409 that isn't a branch conflict

    @Test func pushSnapshotRethrowsAHardcoreDowngrade409AsTheOriginalConflict() async throws {
        let (client, host) = makeStubbedClient()
        URLProtocolStubRegistry.shared.setResponse(
            StubbedResponse(statusCode: 409, body: Self.hardcoreDowngradeResponse),
            forHost: host
        )

        do {
            _ = try await client.pushSnapshot(manifest: makeManifest(), parts: makeParts(), deviceId: "device-abc")
            Issue.record("expected pushSnapshot to throw")
        } catch APIClientError.conflict(let body) {
            #expect(body.contains("hardcore_downgrade"))
        }
    }

    // MARK: - pushResult(forConflictBody:) helper

    @Test func pushResultHelperReturnsNilForANonBranchConflictBody() {
        let body = String(data: Self.hardcoreDowngradeResponse, encoding: .utf8)!
        #expect(RommAPIClient.pushResult(forConflictBody: body) == nil)
    }

    @Test func pushResultHelperDecodesABranchConflictBody() throws {
        let body = String(data: Self.branchConflictResponse, encoding: .utf8)!
        let result = try #require(RommAPIClient.pushResult(forConflictBody: body))
        guard case .branched(let current, let branch) = result else {
            Issue.record("expected .branched, got \(result)")
            return
        }
        #expect(current?.id == 8)
        #expect(branch.id == 10)
    }
}
