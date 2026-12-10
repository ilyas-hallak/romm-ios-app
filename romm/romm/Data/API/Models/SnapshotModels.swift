//
//  SnapshotModels.swift
//  romm
//
//  DTOs for the RomM 5.5 snapshot-sync API (channels + snapshots). See #226.
//

import Foundation

// MARK: - Channels

/// One save channel for a ROM file, as returned by `GET /api/channels`.
struct ChannelSchema: Codable, Equatable {
    let id: String
    let label: String
    let isOwn: Bool
    let romFileId: Int?
    let currentSnapshotId: Int?
    let current: SnapshotSchema?

    enum CodingKeys: String, CodingKey {
        case id, label
        case isOwn = "is_own"
        case romFileId = "rom_file_id"
        case currentSnapshotId = "current_snapshot_id"
        case current
    }

    init(id: String, label: String, isOwn: Bool, romFileId: Int?, currentSnapshotId: Int?, current: SnapshotSchema?) {
        self.id = id
        self.label = label
        self.isOwn = isOwn
        self.romFileId = romFileId
        self.currentSnapshotId = currentSnapshotId
        self.current = current
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        label = container.decodeFlexibleString(forKey: .label, default: "")
        isOwn = container.decodeFlexibleBool(forKey: .isOwn, default: false)
        romFileId = try? container.decodeIfPresent(Int.self, forKey: .romFileId)
        currentSnapshotId = try? container.decodeIfPresent(Int.self, forKey: .currentSnapshotId)
        current = try? container.decodeIfPresent(SnapshotSchema.self, forKey: .current)
    }
}

// MARK: - Snapshots

/// One snapshot of a channel's save states, as returned embedded in a
/// `ChannelSchema` or as the body of `POST /api/snapshots`.
struct SnapshotSchema: Codable, Equatable {
    let id: Int
    let kind: String
    let channelId: String?
    let createdAt: Date
    let states: [String: [String: SnapshotStateSchema]]

    enum CodingKeys: String, CodingKey {
        case id, kind
        case channelId = "channel_id"
        case createdAt = "created_at"
        case states
    }

    init(id: Int, kind: String, channelId: String?, createdAt: Date, states: [String: [String: SnapshotStateSchema]]) {
        self.id = id
        self.kind = kind
        self.channelId = channelId
        self.createdAt = createdAt
        self.states = states
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        kind = container.decodeFlexibleString(forKey: .kind, default: "")
        channelId = try? container.decodeIfPresent(String.self, forKey: .channelId)
        createdAt = try container.decodeFlexibleDate(forKey: .createdAt)
        states = (try? container.decodeIfPresent([String: [String: SnapshotStateSchema]].self, forKey: .states)) ?? [:]
    }
}

/// One state file within a snapshot, keyed by core and slot in `SnapshotSchema.states`.
struct SnapshotStateSchema: Codable, Equatable {
    let id: Int
    let fileName: String
    let contentHash: String?

    enum CodingKeys: String, CodingKey {
        case id
        case fileName = "file_name"
        case contentHash = "content_hash"
    }

    init(id: Int, fileName: String, contentHash: String?) {
        self.id = id
        self.fileName = fileName
        self.contentHash = contentHash
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        fileName = container.decodeFlexibleString(forKey: .fileName, default: "")
        contentHash = try? container.decodeIfPresent(String.self, forKey: .contentHash)
    }
}

/// Body of a 409 response to `POST /api/snapshots`: the push was stored as a
/// branch instead of advancing the channel. Decoding this fails on purpose
/// when the 409 means something else, e.g. `{"hardcore_downgrade": true}`,
/// which has no `branch` key.
struct SnapshotConflictSchema: Codable, Equatable {
    let current: SnapshotSchema?
    let branch: SnapshotSchema
}

// MARK: - Push

/// Body of `POST /api/snapshots`, sent as the `manifest` form field.
///
/// `expectedCurrentId` and `parentSnapshotId` are encoded as an explicit
/// `null` rather than omitted when nil: the server tells a missing key
/// (unconditional push) apart from an explicit null (expect/branch from
/// nothing). There is deliberately no `save` key anywhere here; its absence
/// is what makes the server carry the battery save forward from the parent.
struct SnapshotManifest: Encodable, Equatable {
    let romFileId: Int
    let channelId: String?
    let label: String?
    let expectedCurrentId: Int?
    let parentSnapshotId: Int?
    let emulator: String?
    let states: [String: [String: String]]

    enum CodingKeys: String, CodingKey {
        case romFileId = "rom_file_id"
        case channelId = "channel_id"
        case label
        case expectedCurrentId = "expected_current_id"
        case parentSnapshotId = "parent_snapshot_id"
        case emulator
        case states
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(romFileId, forKey: .romFileId)
        try container.encodeIfPresent(channelId, forKey: .channelId)
        try container.encodeIfPresent(label, forKey: .label)
        try Self.encodeExplicitNull(expectedCurrentId, forKey: .expectedCurrentId, in: &container)
        try Self.encodeExplicitNull(parentSnapshotId, forKey: .parentSnapshotId, in: &container)
        try container.encodeIfPresent(emulator, forKey: .emulator)
        try container.encode(states, forKey: .states)
    }

    private static func encodeExplicitNull(
        _ value: Int?,
        forKey key: CodingKeys,
        in container: inout KeyedEncodingContainer<CodingKeys>
    ) throws {
        if let value {
            try container.encode(value, forKey: key)
        } else {
            try container.encodeNil(forKey: key)
        }
    }
}

/// One state file to upload alongside a `SnapshotManifest`, sent as the
/// `state:<core>:<slot>` (and optional `state:<core>:<slot>:screenshot`) parts.
struct SnapshotStatePart: Equatable {
    let core: String
    let slot: String
    let data: Data
    let screenshot: Data?
}

/// What pushing a snapshot resulted in: the server either advanced the
/// channel, or stored the push as a branch because `expectedCurrentId` was
/// stale.
enum SnapshotPushResult: Equatable {
    case stored(SnapshotSchema)
    case branched(current: SnapshotSchema?, branch: SnapshotSchema)
}
