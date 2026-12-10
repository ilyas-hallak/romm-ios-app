import Foundation

final class SnapshotsRepository: PSnapshotsRepository {
    private let logger = Logger.data
    private let apiClient: PRommAPIClient

    init(apiClient: PRommAPIClient) {
        self.apiClient = apiClient
    }

    func listChannels(romFileIds: [Int], deviceId: String?) async throws -> [ChannelSchema] {
        logger.info("☁️ Listing save channels for rom file ids \(romFileIds)")
        return try await apiClient.getSaveChannels(romFileIds: romFileIds, deviceId: deviceId)
    }

    func push(
        manifest: SnapshotManifest,
        parts: [SnapshotStatePart],
        deviceId: String?
    ) async throws -> SnapshotPushResult {
        logger.info("☁️ Pushing snapshot romFileId=\(manifest.romFileId) parts=\(parts.count)")
        return try await apiClient.pushSnapshot(manifest: manifest, parts: parts, deviceId: deviceId)
    }
}
