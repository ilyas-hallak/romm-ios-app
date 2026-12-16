import Foundation

protocol PFindStateChannelUseCase {
    func execute(romId: Int, deviceId: String?) async throws -> StateChannelTarget
}

/// Resolves which file a ROM's save states sync against and the channel the
/// server already holds for it, if any.
///
/// Depends on `PRommAPIClient` directly for the ROM's file list: the only
/// place that carries it is `DetailedRomSchema.files`, and `PRomsRepository`
/// maps ROM details into a domain model that drops the file list, so there is
/// no repository seam to go through for it (see `ROMDetailsFileListProvider`,
/// which does the same for the download queue).
final class FindStateChannelUseCase: PFindStateChannelUseCase {
    private let apiClient: PRommAPIClient
    private let snapshotsRepository: PSnapshotsRepository

    init(apiClient: PRommAPIClient, snapshotsRepository: PSnapshotsRepository) {
        self.apiClient = apiClient
        self.snapshotsRepository = snapshotsRepository
    }

    func execute(romId: Int, deviceId: String?) async throws -> StateChannelTarget {
        let details = try await apiClient.getRomDetails(id: romId)
        guard let syncFile = SaveChannelPicker.syncFile(in: details.files) else {
            throw SnapshotSyncError.noSyncFile(romId: romId)
        }

        let gameFileIds = SaveChannelPicker.gameFileIds(in: details.files)
        let channels = try await snapshotsRepository.listChannels(romFileIds: gameFileIds, deviceId: deviceId)
        let channel = SaveChannelPicker.stateChannel(in: channels, syncFileId: syncFile.id)

        return StateChannelTarget(romFileId: channel?.romFileId ?? syncFile.id, channel: channel)
    }
}

protocol PPushSnapshotUseCase {
    func execute(
        manifest: SnapshotManifest,
        parts: [SnapshotStatePart],
        deviceId: String?
    ) async throws -> SnapshotPushResult
}

final class PushSnapshotUseCase: PPushSnapshotUseCase {
    private let repository: PSnapshotsRepository
    init(repository: PSnapshotsRepository) { self.repository = repository }
    func execute(
        manifest: SnapshotManifest,
        parts: [SnapshotStatePart],
        deviceId: String?
    ) async throws -> SnapshotPushResult {
        try await repository.push(manifest: manifest, parts: parts, deviceId: deviceId)
    }
}
