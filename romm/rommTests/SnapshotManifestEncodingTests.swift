//
//  SnapshotManifestEncodingTests.swift
//  rommTests
//
//  `SnapshotManifest` hand-writes `encode(to:)` so `expected_current_id` and
//  `parent_snapshot_id` can come out as an explicit JSON `null` rather than a
//  dropped key, which is how the server tells "unconditional push" apart from
//  "expect/branch from nothing". These pin that behavior down, alongside the
//  other optionals staying plain omit-when-nil and `save` never appearing.
//

import Foundation
import Testing
@testable import romm

@MainActor
struct SnapshotManifestEncodingTests {

    private func encode(_ manifest: SnapshotManifest) throws -> [String: Any] {
        let data = try JSONEncoder().encode(manifest)
        return try JSONSerialization.jsonObject(with: data) as! [String: Any]
    }

    private func makeManifest(
        channelId: String? = nil,
        label: String? = nil,
        expectedCurrentId: Int? = nil,
        parentSnapshotId: Int? = nil,
        emulator: String? = nil
    ) -> SnapshotManifest {
        SnapshotManifest(
            romFileId: 42,
            channelId: channelId,
            label: label,
            expectedCurrentId: expectedCurrentId,
            parentSnapshotId: parentSnapshotId,
            emulator: emulator,
            states: ["delta-ios": ["slot0": "abc123"]]
        )
    }

    @Test func encodesExplicitNullForExpectedCurrentIdWhenNil() throws {
        let json = try encode(makeManifest())
        #expect(json["expected_current_id"] is NSNull)
    }

    @Test func encodesExplicitNullForParentSnapshotIdWhenNil() throws {
        let json = try encode(makeManifest())
        #expect(json["parent_snapshot_id"] is NSNull)
    }

    @Test func encodesExpectedCurrentIdWhenSet() throws {
        let json = try encode(makeManifest(expectedCurrentId: 7))
        #expect(json["expected_current_id"] as? Int == 7)
    }

    @Test func encodesParentSnapshotIdWhenSet() throws {
        let json = try encode(makeManifest(parentSnapshotId: 7))
        #expect(json["parent_snapshot_id"] as? Int == 7)
    }

    @Test func omitsChannelIdWhenNil() throws {
        let json = try encode(makeManifest())
        #expect(json["channel_id"] == nil)
    }

    @Test func includesChannelIdWhenSet() throws {
        let json = try encode(makeManifest(channelId: "chan-1"))
        #expect(json["channel_id"] as? String == "chan-1")
    }

    @Test func omitsLabelWhenNil() throws {
        let json = try encode(makeManifest())
        #expect(json["label"] == nil)
    }

    @Test func includesLabelWhenSet() throws {
        let json = try encode(makeManifest(label: "battery"))
        #expect(json["label"] as? String == "battery")
    }

    @Test func omitsEmulatorWhenNil() throws {
        let json = try encode(makeManifest())
        #expect(json["emulator"] == nil)
    }

    @Test func includesEmulatorWhenSet() throws {
        let json = try encode(makeManifest(emulator: "mgba"))
        #expect(json["emulator"] as? String == "mgba")
    }

    @Test func neverEncodesASaveKey() throws {
        let json = try encode(makeManifest())
        #expect(json["save"] == nil)
    }

    @Test func encodesRomFileIdAndStates() throws {
        let json = try encode(makeManifest())
        #expect(json["rom_file_id"] as? Int == 42)
        let states = try #require(json["states"] as? [String: [String: String]])
        #expect(states["delta-ios"]?["slot0"] == "abc123")
    }
}
