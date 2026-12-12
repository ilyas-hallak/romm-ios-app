//
//  ChannelSchemaDecodingTests.swift
//  rommTests
//
//  Decodes a realistic `GET /api/channels` response, including a nested
//  current snapshot with per-core/per-slot states, and some fields this
//  model deliberately ignores.
//

import Foundation
import Testing
@testable import romm

@MainActor
struct ChannelSchemaDecodingTests {

    private static let json = Data("""
    [
      {
        "id": "4f6b1f0a-1234-4b7a-9d3a-abcdef012345",
        "label": "battery",
        "is_own": true,
        "rom_file_id": 42,
        "current_snapshot_id": 8,
        "current": {
          "id": 8,
          "kind": "channel",
          "channel_id": "4f6b1f0a-1234-4b7a-9d3a-abcdef012345",
          "created_at": "2026-01-15T10:30:00Z",
          "states": {
            "delta-ios": {
              "slot0": {
                "id": 101,
                "file_name": "slot0.state",
                "content_hash": "aabbccdd",
                "unexpected_field": "ignored"
              }
            }
          },
          "some_other_field": "ignored"
        },
        "created_at": "2026-01-10T08:00:00Z",
        "unexpected_field": "ignored"
      },
      {
        "id": "web-player-branch",
        "label": "web-player",
        "is_own": false,
        "rom_file_id": 42,
        "current_snapshot_id": null,
        "current": null
      }
    ]
    """.utf8)

    @Test func decodesEveryChannel() throws {
        let channels = try JSONDecoder().decode([ChannelSchema].self, from: Self.json)
        #expect(channels.count == 2)
    }

    @Test func decodesTopLevelChannelFields() throws {
        let channels = try JSONDecoder().decode([ChannelSchema].self, from: Self.json)
        let own = try #require(channels.first)
        #expect(own.id == "4f6b1f0a-1234-4b7a-9d3a-abcdef012345")
        #expect(own.label == "battery")
        #expect(own.isOwn == true)
        #expect(own.romFileId == 42)
        #expect(own.currentSnapshotId == 8)
    }

    @Test func decodesTheNestedCurrentSnapshot() throws {
        let channels = try JSONDecoder().decode([ChannelSchema].self, from: Self.json)
        let snapshot = try #require(channels.first?.current)
        #expect(snapshot.id == 8)
        #expect(snapshot.kind == "channel")
        #expect(snapshot.channelId == "4f6b1f0a-1234-4b7a-9d3a-abcdef012345")
    }

    @Test func decodesNestedStatesByCoreAndSlot() throws {
        let channels = try JSONDecoder().decode([ChannelSchema].self, from: Self.json)
        let state = try #require(channels.first?.current?.states["delta-ios"]?["slot0"])
        #expect(state.id == 101)
        #expect(state.fileName == "slot0.state")
        #expect(state.contentHash == "aabbccdd")
    }

    @Test func decodesANullCurrentSnapshotAsNil() throws {
        let channels = try JSONDecoder().decode([ChannelSchema].self, from: Self.json)
        #expect(channels.last?.current == nil)
        #expect(channels.last?.currentSnapshotId == nil)
    }
}
