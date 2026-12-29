import Foundation

/// The battery had nothing to carry out a resolution with. Should not happen
/// in practice (a conflict only shows once this device has its own changes),
/// kept as a guard rather than a silent no-op.
enum BatteryConflictResolutionError: Error, LocalizedError {
    case noLocalBattery
    case localBatteryIsBlank
    case noDeviceId

    var errorDescription: String? {
        switch self {
        case .noLocalBattery:
            return String(localized: "No local battery save to keep.")
        case .localBatteryIsBlank:
            return String(localized: "This device's save is blank and would overwrite the server's save with nothing.")
        case .noDeviceId:
            return String(localized: "This device could not be identified to the server. Reconnect and try again.")
        }
    }
}

@MainActor
protocol PBatteryConflictResolver {
    /// Backs up the local battery (unless blank), then downloads and writes
    /// the server's version in its place, and confirms the download so the
    /// next negotiate stops reporting the conflict.
    func keepServer(romId: Int, saveId: Int, serverUpdatedAt: Date?) async throws
    /// Downloads and backs up the server's version (unless blank), then
    /// uploads the local battery, overriding the server's conflict guard.
    /// `saveId` is `nil` when the server has no save for this game.
    func keepThisDevice(romId: Int, saveId: Int?) async throws
}

/// Resolves a battery save conflict once the user has picked a winner for it.
///
/// Lives beside the other sync session services (`SaveSyncRunner`,
/// `CloudSaveSyncService`) rather than as a UseCase: it composes several Save
/// UseCases, and a UseCase may not call another one.
@MainActor
final class BatteryConflictResolver: PBatteryConflictResolver {
    private let logger = Logger.sync

    private let saveStore: PSaveStore
    private let uploadSaveUseCase: PUploadSaveUseCase
    private let downloadSaveUseCase: PDownloadSaveUseCase
    private let syncDevice: PSyncDeviceRepository
    private let getDownloadedROMUseCase: PGetDownloadedROMUseCase
    /// Runs the download/trim/write/confirm chain this resolver shares with
    /// `SaveSyncRunner` and `CloudSaveSyncService` (see issue #212).
    private let batteryDownloadChain: BatteryDownloadChain

    init(
        saveStore: PSaveStore,
        uploadSaveUseCase: PUploadSaveUseCase,
        downloadSaveUseCase: PDownloadSaveUseCase,
        confirmSaveDownloadUseCase: PConfirmSaveDownloadUseCase,
        syncDevice: PSyncDeviceRepository,
        getDownloadedROMUseCase: PGetDownloadedROMUseCase
    ) {
        self.saveStore = saveStore
        self.uploadSaveUseCase = uploadSaveUseCase
        self.downloadSaveUseCase = downloadSaveUseCase
        self.syncDevice = syncDevice
        self.getDownloadedROMUseCase = getDownloadedROMUseCase
        self.batteryDownloadChain = BatteryDownloadChain(
            saveStore: saveStore,
            downloadSaveUseCase: downloadSaveUseCase,
            confirmSaveDownloadUseCase: confirmSaveDownloadUseCase
        )
    }

    func keepServer(romId: Int, saveId: Int, serverUpdatedAt: Date?) async throws {
        guard let deviceId = await syncDevice.deviceId() else {
            throw BatteryConflictResolutionError.noDeviceId
        }
        try backupLocalBatteryIfNeeded(romId: romId)

        let platformSlug = try? getDownloadedROMUseCase.execute(romId: romId).rom.platformSlug
        _ = try await batteryDownloadChain.apply(
            romId: romId, saveId: saveId, deviceId: deviceId,
            serverUpdatedAt: serverUpdatedAt, platformSlug: platformSlug
        ) { _ in true }
        try saveStore.markBatteryChosen(romId: romId)
        try saveStore.setBatteryUndecided(romId: romId, false)
        logger.info("Conflict resolved for ROM \(romId): kept server (save \(saveId))")
    }

    func keepThisDevice(romId: Int, saveId: Int?) async throws {
        guard let deviceId = await syncDevice.deviceId() else {
            throw BatteryConflictResolutionError.noDeviceId
        }
        guard let local = try saveStore.readBattery(romId: romId) else {
            throw BatteryConflictResolutionError.noLocalBattery
        }
        guard !BatterySaveBlank.isBlank(local) else {
            throw BatteryConflictResolutionError.localBatteryIsBlank
        }

        // Downloaded and, when it holds anything, backed up before the local
        // save takes its place: once the upload below lands, this row's
        // current content is gone from the server's own history for this
        // slot (autocleanup may prune it).
        if let saveId {
            let serverData = try await downloadSaveUseCase.execute(id: saveId, deviceId: deviceId, sessionId: nil)
            if !BatterySaveBlank.isBlank(serverData) {
                try saveStore.backupBattery(romId: romId, data: serverData, origin: .server)
            }
        }

        // A fresh POST rather than a PUT on the known row: the row only just
        // lost a conflict, meaning it moved since this device's baseline, so
        // replacing it in place would skip the very guard that caught that.
        // `overwrite` is safe here because the user just picked this device
        // as the winner; `autocleanup` keeps the discarded row as history
        // instead of deleting it outright.
        // Without a known row the guard stays on, one may have appeared since.
        let uploaded = try await uploadSaveUseCase.execute(
            romId: romId,
            emulator: nil,
            slot: SaveSlot.battery,
            deviceId: deviceId,
            sessionId: nil,
            autocleanup: true,
            overwrite: saveId == nil ? nil : true,
            fileName: BatterySaveFileName.fallback(romId: romId),
            fileData: local,
            screenshotData: nil
        )
        // A server row in another slot can be newer than the local file, and the
        // next pull would then undo this choice.
        try? saveStore.setBatteryModifiedAt(romId: romId, date: uploaded.updatedAt)
        try? saveStore.confirmBattery(romId: romId, contentHash: SaveContentHash.of(local))
        logger.info("Conflict resolved for ROM \(romId): kept this device")
    }

    private func backupLocalBatteryIfNeeded(romId: Int) throws {
        guard let local = try saveStore.readBattery(romId: romId), !BatterySaveBlank.isBlank(local) else { return }
        try saveStore.backupBattery(romId: romId, data: local, origin: .local)
    }
}
