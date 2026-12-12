import Foundation

protocol PSnapshotsRepository {
    func listChannels(romFileIds: [Int], deviceId: String?) async throws -> [ChannelSchema]
    func push(
        manifest: SnapshotManifest,
        parts: [SnapshotStatePart],
        deviceId: String?
    ) async throws -> SnapshotPushResult
}
