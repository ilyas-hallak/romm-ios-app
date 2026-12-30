import Foundation

/// Compares a game's battery with the server's when there is no plan to go by.
/// Shared by the start of a game (`OfflineSaveGate`) and `CloudSaveSyncService`.
///
/// Not a UseCase, for the same reason as `BatteryDownloadChain`.
@MainActor
final class UnplannedBatteryCheck {
    struct Result {
        /// `nil` when the server has no save for this game.
        let save: SaveSchema?
        let verdict: UnplannedBattery
    }

    private let saveStore: PSaveStore
    private let listSavesUseCase: PListServerSavesUseCase
    private let downloadSaveUseCase: PDownloadSaveUseCase

    init(saveStore: PSaveStore, listSavesUseCase: PListServerSavesUseCase, downloadSaveUseCase: PDownloadSaveUseCase) {
        self.saveStore = saveStore
        self.listSavesUseCase = listSavesUseCase
        self.downloadSaveUseCase = downloadSaveUseCase
    }

    /// Reads the server's save itself. Its `content_hash` proves nothing, RomM
    /// 4.7 and 4.8 keep the old one when a save is updated in place.
    func run(romId: Int, local: Data?, platformSlug: String?) async throws -> Result {
        guard let save = try await listSavesUseCase.execute(romId: romId).newestAvailable else {
            return Result(save: nil, verdict: .keepLocal)
        }
        // No device id: looking at a save must not count as having synced it.
        let data = try await downloadSaveUseCase.execute(id: save.id, deviceId: nil, sessionId: nil)
        let localDate = saveStore.batteryModifiedAt(romId: romId)
        return Result(save: save, verdict: UnplannedBattery(
            local: local,
            server: GBABatteryFooter.trimmingRTCFooter(from: data, platformSlug: platformSlug),
            confirmedHash: try saveStore.confirmedBatteryHash(romId: romId),
            serverIsNewer: localDate.map { save.updatedAt > $0 } ?? true
        ))
    }
}
