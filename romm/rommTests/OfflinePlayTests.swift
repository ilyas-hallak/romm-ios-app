import Foundation
import Testing
@testable import romm

/// A web player game that ran on this device while the server was gone (#185).
struct OfflinePlayTests {
    private let romId = 7
    private let before = Data([1]), offline = Data([2]), server = Data([3])
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("OfflinePlayTests-\(UUID().uuidString)", isDirectory: true)
    private let store: LocalSaveStoreRepository
    private let offlinePlay: OfflinePlayUseCase
    private let coreFile: CoreBatteryFile

    init() {
        store = LocalSaveStoreRepository(rootDirectory: root.appendingPathComponent("Saves"))
        offlinePlay = OfflinePlayUseCase(saveStore: store)
        coreFile = CoreBatteryFile(
            url: root.appendingPathComponent("Game.sav"), romId: romId,
            saveStates: EmulatorSaveStatesUseCase(saveStore: store)
        )
    }

    /// The way `NativeEmulatorSession` runs through it.
    private func play(saving data: Data?) throws {
        try offlinePlay.begin(romId: romId)
        _ = coreFile.stage()
        if let data {
            try data.write(to: coreFile.url)
            _ = coreFile.collect()
            offlinePlay.recordProgress(romId: romId)
        }
        offlinePlay.end(romId: romId)
    }

    private func storeSyncedSave() throws {
        try store.writeBattery(romId: romId, data: before)
        try store.confirmBattery(romId: romId, contentHash: SaveContentHash.of(before))
    }

    private var backups: [Data] {
        get throws {
            try store.listBatteryBackups(romId: romId).map { try store.readBatteryBackup(romId: romId, fileName: $0.fileName) }
        }
    }

    // MARK: - Playing

    @Test func progressIsHeldBackAndTheSaveFromBeforeIsSetAside() throws {
        try storeSyncedSave()

        try play(saving: offline)

        #expect(try store.readBattery(romId: romId) == offline)
        #expect(store.isBatteryUndecided(romId: romId))
        #expect(try backups == [before])
    }

    @Test func aGameThatWasNotSavedLeavesNothingToDecide() throws {
        try storeSyncedSave()

        try play(saving: nil)

        #expect(!store.isBatteryUndecided(romId: romId))
    }

    @Test func aGameWithoutAnySaveLeavesNothingToDecide() throws {
        try play(saving: nil)

        #expect(!store.isBatteryUndecided(romId: romId))
    }

    /// Without `end` nothing says that the core has not saved since.
    @Test func aCrashKeepsTheSaveUndecided() throws {
        try storeSyncedSave()

        try offlinePlay.begin(romId: romId)

        #expect(store.isBatteryUndecided(romId: romId))
    }

    /// An upload from before the session can still report back during it.
    @Test func aLateConfirmationOfTheOldSaveDecidesNothing() throws {
        try storeSyncedSave()
        try play(saving: offline)

        try store.confirmBattery(romId: romId, contentHash: SaveContentHash.of(before))

        #expect(store.isBatteryUndecided(romId: romId))
    }

    // MARK: - Deciding

    /// The core's file is newer than the server's save, which must not bring
    /// the offline save back on the next start.
    @Test @MainActor func choosingTheServerSurvivesTheNextStart() async throws {
        try storeSyncedSave()
        try play(saving: offline)

        try await makeResolver().keepServer(romId: romId, saveId: 5, serverUpdatedAt: Date(timeIntervalSinceNow: -3_600))
        let outcome = coreFile.stage()

        #expect(outcome == .staged)
        #expect(try Data(contentsOf: coreFile.url) == server)
        #expect(try store.readBattery(romId: romId) == server)
        #expect(!store.isBatteryUndecided(romId: romId))
        #expect(try backups.contains(offline))
    }

    /// The core saved right before a crash, so the store never got it.
    @Test @MainActor func aCoreSaveNobodySawIsSetAsideWhenTheServerIsChosen() async throws {
        try storeSyncedSave()
        try offlinePlay.begin(romId: romId)
        try offline.write(to: coreFile.url)

        try await makeResolver().keepServer(romId: romId, saveId: 5, serverUpdatedAt: Date(timeIntervalSinceNow: -3_600))
        _ = coreFile.stage()

        #expect(try store.readBattery(romId: romId) == server)
        #expect(try backups.contains(offline))
    }

    @Test @MainActor func playingOnAfterChoosingTheServerCounts() async throws {
        try play(saving: offline)
        try await makeResolver().keepServer(romId: romId, saveId: 5, serverUpdatedAt: Date(timeIntervalSinceNow: -3_600))
        _ = coreFile.stage()

        let later = Data([4])
        try later.write(to: coreFile.url)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: 60)], ofItemAtPath: coreFile.url.path)

        #expect(coreFile.stage() == .adoptedCoreFile(later))
    }

    /// A web save in another slot can be newer than the local file.
    @Test @MainActor func choosingThisDeviceSetsTheServersSaveAsideAndTakesTheUploadsDate() async throws {
        try play(saving: offline)
        let uploads = RecordingUpload(updatedAt: Date(timeIntervalSinceNow: 600))

        try await makeResolver(uploads: uploads).keepThisDevice(romId: romId, saveId: 5)

        #expect(uploads.uploaded == [offline])
        #expect(uploads.overwrites == [true])
        #expect(try backups.contains(server))
        #expect(!store.isBatteryUndecided(romId: romId))
        #expect(abs(try #require(store.batteryModifiedAt(romId: romId)).timeIntervalSince(uploads.updatedAt)) < 1)
    }

    @Test @MainActor func theFirstUploadKeepsTheServersGuardOn() async throws {
        try play(saving: offline)
        let uploads = RecordingUpload(updatedAt: Date())

        try await makeResolver(uploads: uploads).keepThisDevice(romId: romId, saveId: nil)

        #expect(uploads.overwrites == [nil])
        #expect(!store.isBatteryUndecided(romId: romId))
    }

    @MainActor private func makeResolver(uploads: RecordingUpload = RecordingUpload(updatedAt: Date())) -> BatteryConflictResolver {
        BatteryConflictResolver(
            saveStore: store, uploadSaveUseCase: uploads, downloadSaveUseCase: ServerSave(data: server),
            confirmSaveDownloadUseCase: NoConfirmation(), syncDevice: KnownDevice(), getDownloadedROMUseCase: NoDownloadedROM()
        )
    }

    // MARK: - Restoring

    @Test func aRestoredBackupReplacesTheSaveAndWaitsForADecision() throws {
        try storeSyncedSave()
        try play(saving: offline)
        try store.setBatteryUndecided(romId: romId, false)
        let backup = try #require(try store.listBatteryBackups(romId: romId).first)

        try RestoreBatteryBackupUseCase(saveStore: store).execute(romId: romId, backup: backup)

        #expect(try store.readBattery(romId: romId) == before)
        #expect(try backups.contains(offline))
        #expect(store.isBatteryUndecided(romId: romId))
        #expect(coreFile.stage() == .staged)
        #expect(try Data(contentsOf: coreFile.url) == before)
    }

    @Test func otherFilesAreNoBackups() {
        let name = BatteryBackupNaming.fileName(at: Date(timeIntervalSince1970: 100), origin: .server)

        #expect(BatteryBackupNaming.backup(fileName: name, sizeBytes: 4)
            == BatteryBackup(fileName: name, date: Date(timeIntervalSince1970: 100), origin: .server, sizeBytes: 4))
        #expect(BatteryBackupNaming.backup(fileName: "battery-now-local.sav", sizeBytes: 4) == nil)
        #expect(BatteryBackupNaming.backup(fileName: ".DS_Store", sizeBytes: 4) == nil)
    }
}

// MARK: - Fakes

private final class RecordingUpload: PUploadSaveUseCase, @unchecked Sendable {
    let updatedAt: Date
    private(set) var uploaded: [Data] = []
    private(set) var overwrites: [Bool?] = []

    init(updatedAt: Date) { self.updatedAt = updatedAt }

    func execute(
        romId: Int, emulator: String?, slot: String?, deviceId: String?, sessionId: String?, autocleanup: Bool?,
        overwrite: Bool?, fileName: String, fileData: Data, screenshotData: Data?
    ) async throws -> SaveSchema {
        uploaded.append(fileData)
        overwrites.append(overwrite)
        return SaveSchema(
            id: 9, romId: romId, userId: 1, fileName: fileName, fileNameNoTags: fileName, fileNameNoExt: fileName,
            fileExtension: "sav", filePath: "", fileSizeBytes: fileData.count, fullPath: "", downloadPath: "",
            missingFromFs: false, createdAt: updatedAt, updatedAt: updatedAt, emulator: nil, screenshot: nil
        )
    }
}

private struct ServerSave: PDownloadSaveUseCase {
    let data: Data
    func execute(id: Int, deviceId: String?, sessionId: String?) async throws -> Data { data }
}

private struct NoConfirmation: PConfirmSaveDownloadUseCase {
    func execute(id: Int, deviceId: String) async throws -> SaveSchema { throw URLError(.badServerResponse) }
}

private struct NoDownloadedROM: PGetDownloadedROMUseCase {
    func execute(romId: Int) throws -> ResolvedDownloadedROM { throw GetDownloadedROMError.notDownloaded }
}

private struct KnownDevice: PSyncDeviceRepository {
    func syncAPIAvailability() async -> SyncAPIAvailability { .available }
    func snapshotSyncAvailable() async -> Bool { false }
    func deviceId() async -> String? { "device" }
    func forgetDevice() {}
    func completeSyncSession(sessionId: String, operationsCompleted: Int, operationsFailed: Int) async throws {}
}
