import Testing
import Foundation
@testable import romm

// MARK: - Fakes

private final class FakeUploadSaveUseCase: PUploadSaveUseCase, @unchecked Sendable {
    var errorForRomId: [Int: Error] = [:]
    var whileUploading: (() -> Void)?
    private(set) var calls: [(romId: Int, emulator: String?, slot: String?, deviceId: String?, sessionId: String?, autocleanup: Bool?, overwrite: Bool?, fileName: String, fileData: Data)] = []
    private var nextId = 1000

    func execute(romId: Int, emulator: String?, slot: String?, deviceId: String?, sessionId: String?, autocleanup: Bool?, overwrite: Bool?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> SaveSchema {
        if let error = errorForRomId[romId] { throw error }
        whileUploading?()
        calls.append((romId, emulator, slot, deviceId, sessionId, autocleanup, overwrite, fileName, fileData))
        nextId += 1
        return Self.makeSchema(id: nextId, romId: romId, fileName: fileName)
    }

    static func makeSchema(
        id: Int, romId: Int, fileName: String, updatedAt: Date = Date(),
        slot: String? = nil, contentHash: String? = nil
    ) -> SaveSchema {
        SaveSchema(
            id: id, romId: romId, userId: 1, fileName: fileName, fileNameNoTags: fileName,
            fileNameNoExt: fileName, fileExtension: "sav", filePath: "", fileSizeBytes: 0,
            fullPath: "", downloadPath: "", missingFromFs: false, createdAt: updatedAt,
            updatedAt: updatedAt, emulator: nil, screenshot: nil, slot: slot, contentHash: contentHash
        )
    }
}

private final class FakeDownloadSaveUseCase: PDownloadSaveUseCase, @unchecked Sendable {
    var dataForId: [Int: Data] = [:]
    var whileDownloading: (() -> Void)?
    private(set) var calls: [(id: Int, deviceId: String?, sessionId: String?)] = []

    func execute(id: Int, deviceId: String?, sessionId: String?) async throws -> Data {
        whileDownloading?()
        calls.append((id, deviceId, sessionId))
        guard let data = dataForId[id] else { throw URLError(.fileDoesNotExist) }
        return data
    }
}

/// Resolves a ROM's platform slug the same way `SaveSyncRunner` would through
/// the real local-ROM lookup. Absent from `platformSlugByRomId` (as for a ROM
/// this device never downloaded) throws, matching `GetDownloadedROMUseCase`.
private final class FakeGetDownloadedROMUseCase: PGetDownloadedROMUseCase, @unchecked Sendable {
    var platformSlugByRomId: [Int: String] = [:]

    func execute(romId: Int) throws -> ResolvedDownloadedROM {
        guard let platformSlug = platformSlugByRomId[romId] else { throw GetDownloadedROMError.notDownloaded }
        let rom = DownloadedROM(
            id: romId, name: "Test ROM", platformName: platformSlug, platformSlug: platformSlug,
            downloadedAt: Date(), totalSizeBytes: 0, localDirectory: "", files: [], urlCover: nil
        )
        return ResolvedDownloadedROM(rom: rom, baseURL: URL(fileURLWithPath: "/tmp"))
    }
}

private final class FakeConfirmSaveDownloadUseCase: PConfirmSaveDownloadUseCase, @unchecked Sendable {
    var error: Error?
    private(set) var calls: [(id: Int, deviceId: String)] = []

    func execute(id: Int, deviceId: String) async throws -> SaveSchema {
        calls.append((id, deviceId))
        if let error { throw error }
        return FakeUploadSaveUseCase.makeSchema(id: id, romId: 0, fileName: "battery.sav")
    }
}

/// Only exercised by the external-upload freshness gate now; battery upload
/// and download are resolved from the plan itself (see `SyncPreviewOperation`).
private final class FakeListServerSavesUseCase: PListServerSavesUseCase, @unchecked Sendable {
    var savesByRomId: [Int: [SaveSchema]] = [:]
    var whileListing: (() -> Void)?
    private(set) var requestedRomIds: [Int] = []

    func execute(romId: Int) async throws -> [SaveSchema] {
        whileListing?()
        requestedRomIds.append(romId)
        return savesByRomId[romId] ?? []
    }
}

private final class FakeListServerStatesUseCase: PListServerStatesUseCase, @unchecked Sendable {
    var statesByRomId: [Int: [StateSchema]] = [:]
    var errorForRomId: [Int: Error] = [:]

    func execute(romId: Int) async throws -> [StateSchema] {
        if let error = errorForRomId[romId] { throw error }
        return statesByRomId[romId] ?? []
    }

    static func makeSchema(id: Int, romId: Int, fileName: String, updatedAt: Date) -> StateSchema {
        StateSchema(
            id: id, romId: romId, userId: 1, fileName: fileName, fileNameNoTags: fileName,
            fileNameNoExt: fileName, fileExtension: "state", filePath: "", fileSizeBytes: 0,
            fullPath: "", downloadPath: "", missingFromFs: false, createdAt: updatedAt,
            updatedAt: updatedAt, emulator: nil, screenshot: nil
        )
    }
}

private final class FakeUploadStateUseCase: PUploadStateUseCase, @unchecked Sendable {
    private(set) var calls: [(romId: Int, fileName: String, fileData: Data)] = []
    private var nextId = 2000

    func execute(romId: Int, emulator: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> StateSchema {
        calls.append((romId, fileName, fileData))
        nextId += 1
        return FakeListServerStatesUseCase.makeSchema(id: nextId, romId: romId, fileName: fileName, updatedAt: Date())
    }
}

private final class FakeUpdateStateUseCase: PUpdateStateUseCase, @unchecked Sendable {
    var errorForId: [Int: Error] = [:]
    private(set) var calls: [(id: Int, fileName: String, fileData: Data)] = []

    func execute(id: Int, emulator: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> StateSchema {
        if let error = errorForId[id] { throw error }
        calls.append((id, fileName, fileData))
        return FakeListServerStatesUseCase.makeSchema(id: id, romId: 0, fileName: fileName, updatedAt: Date())
    }
}

private final class FakeDownloadStateUseCase: PDownloadStateUseCase, @unchecked Sendable {
    var dataForId: [Int: Data] = [:]
    var whileDownloading: (() -> Void)?
    private(set) var requestedIds: [Int] = []

    func execute(id: Int) async throws -> Data {
        whileDownloading?()
        requestedIds.append(id)
        guard let data = dataForId[id] else { throw URLError(.fileDoesNotExist) }
        return data
    }
}

private final class FakeCompleteSyncSessionUseCase: PCompleteSyncSessionUseCase, @unchecked Sendable {
    var error: Error?
    private(set) var calls: [(sessionId: String, operationsCompleted: Int, operationsFailed: Int)] = []

    func execute(sessionId: String, operationsCompleted: Int, operationsFailed: Int) async throws {
        calls.append((sessionId, operationsCompleted, operationsFailed))
        if let error { throw error }
    }
}

private final class FakeRecordSaveSyncRunUseCase: PRecordSaveSyncRunUseCase, @unchecked Sendable {
    private(set) var recorded: [SaveSyncOutcome] = []
    func execute(_ outcome: SaveSyncOutcome) { recorded.append(outcome) }
}

/// Grants a plain (non security-scoped) folder so tests can put files on disk
/// without needing a real user-picked bookmark.
private final class FakeExternalSaveFolderStore: PExternalSaveFolderStore, @unchecked Sendable {
    var grantsByEmulator: [ExternalEmulatorID: URL] = [:]

    func remember(folderURL: URL, for emulator: ExternalEmulatorID) throws {
        grantsByEmulator[emulator] = folderURL
    }
    func grantedFolder(for emulator: ExternalEmulatorID) -> ExternalSaveFolderGrant? {
        guard let url = grantsByEmulator[emulator] else { return nil }
        return ExternalSaveFolderGrant(url: url, isStale: false, scoped: false)
    }
    func forget(_ emulator: ExternalEmulatorID) {
        grantsByEmulator[emulator] = nil
    }
    func grantedEmulators() -> [ExternalEmulatorID] { Array(grantsByEmulator.keys) }
}

// MARK: - Tests

@MainActor
struct SaveSyncRunnerTests {

    private func makeStore() -> LocalSaveStoreRepository {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("SaveSyncRunnerTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        return LocalSaveStoreRepository(rootDirectory: tmp)
    }

    private func uploadOp(romId: Int, serverUpdatedAt: Date? = nil, serverFileName: String? = nil) -> SyncPreviewOperation {
        SyncPreviewOperation(
            romId: romId, direction: .upload, serverFileName: serverFileName,
            slot: nil, emulator: nil, reason: nil, serverUpdatedAt: serverUpdatedAt
        )
    }

    private func downloadOp(
        romId: Int, serverFileName: String? = nil, serverUpdatedAt: Date?,
        saveId: Int?, serverContentHash: String? = nil, slot: String? = SaveSlot.battery
    ) -> SyncPreviewOperation {
        SyncPreviewOperation(
            romId: romId, direction: .download, serverFileName: serverFileName,
            slot: slot, emulator: nil, reason: nil, serverUpdatedAt: serverUpdatedAt,
            saveId: saveId, serverContentHash: serverContentHash
        )
    }

    private func conflictOp(romId: Int) -> SyncPreviewOperation {
        SyncPreviewOperation(
            romId: romId, direction: .conflict, serverFileName: nil,
            slot: nil, emulator: nil, reason: "Both sides changed", serverUpdatedAt: nil
        )
    }

    private struct Fakes {
        let uploadSave = FakeUploadSaveUseCase()
        let downloadSave = FakeDownloadSaveUseCase()
        let confirmDownload = FakeConfirmSaveDownloadUseCase()
        let listSaves = FakeListServerSavesUseCase()
        let listStates = FakeListServerStatesUseCase()
        let uploadState = FakeUploadStateUseCase()
        let updateState = FakeUpdateStateUseCase()
        let downloadState = FakeDownloadStateUseCase()
        let completeSession = FakeCompleteSyncSessionUseCase()
        let folderStore = FakeExternalSaveFolderStore()
        let recordRun = FakeRecordSaveSyncRunUseCase()
        let getDownloadedROM = FakeGetDownloadedROMUseCase()
    }

    private func makeRunner(
        store: PSaveStore, fakes: Fakes, serverData: PServerDataScope = SingleServerDataScope()
    ) -> SaveSyncRunner {
        SaveSyncRunner(
            saveStore: store,
            uploadSaveUseCase: fakes.uploadSave,
            downloadSaveUseCase: fakes.downloadSave,
            confirmSaveDownloadUseCase: fakes.confirmDownload,
            listServerSavesUseCase: fakes.listSaves,
            listServerStatesUseCase: fakes.listStates,
            uploadStateUseCase: fakes.uploadState,
            updateStateUseCase: fakes.updateState,
            downloadStateUseCase: fakes.downloadState,
            completeSyncSessionUseCase: fakes.completeSession,
            externalSaveFolderStore: fakes.folderStore,
            recordRunUseCase: fakes.recordRun,
            getDownloadedROMUseCase: fakes.getDownloadedROM,
            serverData: serverData
        )
    }

    /// The save can have changed since the plan was made.
    @Test(arguments: [true, false])
    func aSettledConflictReplacesOnlyASyncedSave(isStillSynced: Bool) async throws {
        let store = makeStore(), local = Data([0x01]), server = Data([0x02])
        try store.writeBattery(romId: 1, data: local)
        if isStillSynced { try store.confirmBattery(romId: 1, contentHash: SaveContentHash.of(local)) }
        let fakes = Fakes()
        fakes.downloadSave.dataForId[5] = server
        var settled = downloadOp(romId: 1, serverUpdatedAt: Date(timeIntervalSinceNow: -3_600), saveId: 5)
        settled.replacesSyncedSave = true

        let report = await makeRunner(store: store, fakes: fakes).run(
            preview: SyncPreview(deviceId: "d1", reportedSaveCount: 1, operations: [settled]), externalScans: [:], stateRomIds: []
        )

        #expect(try store.readBattery(romId: 1) == (isStillSynced ? server : local))
        #expect(report.downloaded == (isStillSynced ? 1 : 0))
        #expect(report.skippedConflicts == (isStillSynced ? 0 : 1))
        #expect(try store.listBatteryBackups(romId: 1).count == (isStillSynced ? 1 : 0))
    }

    /// The plan can be older than the offline session (#185).
    @Test func anUndecidedBatteryIsLeftAlone() async throws {
        let store = makeStore()
        for romId in [1, 2] {
            try store.writeBattery(romId: romId, data: Data([0x01]))
            try store.setBatteryUndecided(romId: romId, true)
        }
        try store.setBatteryModifiedAt(romId: 2, date: .distantPast)
        let fakes = Fakes()
        fakes.downloadSave.dataForId[5] = Data([0x02])
        let preview = SyncPreview(deviceId: "device-1", reportedSaveCount: 2, operations: [
            uploadOp(romId: 1, serverUpdatedAt: nil), downloadOp(romId: 2, serverUpdatedAt: Date(), saveId: 5)
        ])

        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: [])

        #expect(report.uploaded == 0 && report.downloaded == 0)
        #expect(fakes.uploadSave.calls.isEmpty)
        #expect(try store.readBattery(romId: 2) == Data([0x01]))
    }

    // MARK: - Signing in elsewhere during a run (#227)

    /// Ids of the first server mean other games on the second one, so nothing
    /// that is still on its way may be stored or sent any more.
    @Test func aRunStopsWhenAnotherServerIsSignedInTo() async throws {
        let device = try TestDevice()
        let own = Data([0x01]), downloaded = Data([0x02])
        device.signIn(to: "https://friend.example")
        try device.saves.writeBattery(romId: 2, data: own)
        try device.saves.setBatteryModifiedAt(romId: 2, date: .distantPast)
        try device.saves.writeState(romId: 3, slot: 0, data: own)
        device.signIn(to: "https://home.example")
        try device.saves.writeState(romId: 3, slot: 0, data: own)

        let fakes = Fakes()
        fakes.downloadSave.dataForId[9] = downloaded
        fakes.downloadSave.whileDownloading = { device.signIn(to: "https://friend.example") }
        let (scope, store) = device.syncAccess()
        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: Date(), saveId: 9)]
        )
        _ = await makeRunner(store: store, fakes: fakes, serverData: scope)
            .run(preview: preview, externalScans: [:], stateRomIds: [3])

        #expect(try device.saves.readBattery(romId: 2) == own)
        #expect(fakes.confirmDownload.calls.isEmpty)
        #expect(fakes.uploadState.calls.isEmpty)
    }

    /// The same bytes on both servers, so a hash filed under the wrong one
    /// would pass off a save as safe that its server never got (#216).
    @Test func anUploadThatEndsAfterASwitchConfirmsNothingForTheNextServer() async throws {
        let device = try TestDevice()
        for url in ["https://friend.example", "https://home.example"] {
            device.signIn(to: url)
            try device.saves.writeBattery(romId: 7, data: Data([0x01]))
        }

        let fakes = Fakes()
        fakes.uploadSave.whileUploading = { device.signIn(to: "https://friend.example") }
        let (scope, store) = device.syncAccess()
        _ = await makeRunner(store: store, fakes: fakes, serverData: scope).run(
            preview: SyncPreview(deviceId: "d1", reportedSaveCount: 1, operations: [uploadOp(romId: 7)]),
            externalScans: [:], stateRomIds: []
        )

        #expect(fakes.uploadSave.calls.count == 1)
        #expect(!device.saves.isBatteryOnServer(romId: 7))
        device.signIn(to: "https://home.example")
        #expect(!device.saves.isBatteryOnServer(romId: 7))
    }

    @Test func aStateDownloadedMeanwhileIsNotStoredForAnotherServer() async throws {
        let device = try TestDevice()
        let own = Data([0x01])
        device.signIn(to: "https://friend.example")
        try device.saves.writeState(romId: 3, slot: 0, data: own)
        device.signIn(to: "https://home.example")

        let fakes = Fakes()
        fakes.listStates.statesByRomId[3] = [FakeListServerStatesUseCase.makeSchema(
            id: 4, romId: 3, fileName: StateSlots.fileName(slot: 0), updatedAt: Date()
        )]
        fakes.downloadState.dataForId[4] = Data([0x02])
        fakes.downloadState.whileDownloading = { device.signIn(to: "https://friend.example") }
        let (scope, store) = device.syncAccess()
        _ = await makeRunner(store: store, fakes: fakes, serverData: scope).run(
            preview: SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: []),
            externalScans: [:], stateRomIds: [3]
        )

        #expect(fakes.downloadState.requestedIds == [4])
        #expect(try device.saves.readState(romId: 3, slot: 0) == own)
    }

    @Test func anExternalSaveIsNotUploadedToTheNextServer() async throws {
        let device = try TestDevice()
        device.signIn(to: "https://home.example")
        let file = device.root.appendingPathComponent("a.srm")
        try Data([0x01]).write(to: file)

        let fakes = Fakes()
        fakes.folderStore.grantsByEmulator[.retroarch] = device.root
        fakes.listSaves.whileListing = { device.signIn(to: "https://friend.example") }
        let (scope, store) = device.syncAccess()
        let scan = ExternalSaveScan(
            emulator: .retroarch,
            matched: [ExternalSaveFile(
                candidate: ExternalSaveCandidate(url: file, fileName: "a.srm", sizeBytes: 1, modifiedAt: Date()),
                romId: 20
            )],
            unmatchedFileNames: [], isStale: false
        )
        _ = await makeRunner(store: store, fakes: fakes, serverData: scope).run(
            preview: SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: []),
            externalScans: [.retroarch: scan], stateRomIds: []
        )

        #expect(fakes.listSaves.requestedRomIds == [20])
        #expect(fakes.uploadSave.calls.isEmpty)
    }

    // MARK: - What the account badge reads

    /// The badge on Home reports the last run rather than negotiating with the
    /// server itself, so a finished run has to leave that record behind.
    @Test func aFinishedRunRecordsWhatItDidForTheAccountBadge() async throws {
        let store = makeStore()
        let fakes = Fakes()

        let preview = SyncPreview(
            deviceId: "d1",
            reportedSaveCount: 0,
            operations: [conflictOp(romId: 5), conflictOp(romId: 6)]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        let recorded = try #require(fakes.recordRun.recorded.last)
        #expect(recorded.conflicts == 2)
        #expect(recorded.conflicts == report.skippedConflicts)
        #expect(recorded.uploaded == report.uploaded)
        #expect(recorded.downloaded == report.downloaded)
        #expect(recorded.failed == report.failed)
    }

    // MARK: - Upload is device-scoped

    /// The plan lists every device's planned operations (see SyncPreview), so
    /// an upload for a ROM this device never wrote a battery save for must be
    /// skipped rather than executed as if it were this device's own change.
    @Test func skipsAnUploadWhenThisDeviceHasNoLocalBatteryFile() async throws {
        let store = makeStore()
        let fakes = Fakes()

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [uploadOp(romId: 42)])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.skipped == 1)
        #expect(report.uploaded == 0)
        #expect(report.failed == 0)
        #expect(fakes.uploadSave.calls.isEmpty)
    }

    @Test func anUploadConfirmsTheSave() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 7, data: Data([0x01]))

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 1, operations: [uploadOp(romId: 7)])
        _ = await makeRunner(store: store, fakes: Fakes()).run(preview: preview, externalScans: [:], stateRomIds: [])

        #expect(store.isBatteryOnServer(romId: 7))
    }

    /// Even with a local file present, a plan computed against a server state
    /// newer than this device's own copy must not be pushed: it is not this
    /// device's change to make.
    @Test func skipsAnUploadWhenThisDevicesCopyIsOlderThanThePlannedServerState() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 7, data: Data([0x01]))
        let oldLocalTime = Date(timeIntervalSince1970: 1_600_000_000)
        try store.setBatteryModifiedAt(romId: 7, date: oldLocalTime)
        let fakes = Fakes()

        let newerServerTime = Date(timeIntervalSince1970: 1_700_000_000)
        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 1, operations: [uploadOp(romId: 7, serverUpdatedAt: newerServerTime)])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.skipped == 1)
        #expect(fakes.uploadSave.calls.isEmpty)
    }

    /// A battery that was never actually written to (every byte 0xFF) must
    /// never go up, or it would overwrite a real server save with nothing
    /// (issue #208).
    @Test func skipsAnUploadWhenTheLocalBatteryIsBlank() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 7, data: Data(repeating: 0xFF, count: 0x8000))
        let fakes = Fakes()

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 1, operations: [uploadOp(romId: 7)])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.skipped == 1)
        #expect(fakes.uploadSave.calls.isEmpty)
    }

    // MARK: - Battery upload sends device/session bookkeeping

    /// Every upload carries this device's id, the session negotiate opened
    /// (when there is one), and `autocleanup=true`; the server is the one
    /// that dedups and prunes now (see the sync API spec), not the client.
    @Test func uploadSendsDeviceIdSessionIdAndAutocleanup() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0xCA, 0xFE]))
        let fakes = Fakes()

        let preview = SyncPreview(deviceId: "device-42", reportedSaveCount: 1, operations: [uploadOp(romId: 1)], sessionId: "session-9")
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.uploaded == 1)
        #expect(fakes.uploadSave.calls.first?.deviceId == "device-42")
        #expect(fakes.uploadSave.calls.first?.sessionId == "session-9")
        #expect(fakes.uploadSave.calls.first?.autocleanup == true)
    }

    /// Without `overwrite` the server refuses its own plan with 409 whenever
    /// the slot already holds a row this device never synced ("Slot has a
    /// newer save since your last sync"), which negotiate answers by planning
    /// the very same upload again: the save would never go up.
    @Test func uploadOverridesTheServersConflictGuardBecauseThePlanDecidedAlready() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0xCA, 0xFE]))
        let fakes = Fakes()

        let preview = SyncPreview(deviceId: "device-42", reportedSaveCount: 1, operations: [uploadOp(romId: 1)], sessionId: nil)
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.uploaded == 1)
        #expect(fakes.uploadSave.calls.first?.overwrite == true)
    }

    /// HTTP 409 means the slot moved on the server since this device's last
    /// sync (the `overwrite` guard, see the sync API spec). Not a failure:
    /// it lands alongside the conflicts negotiate already flagged.
    @Test func uploadConflictLandsInSkippedConflictsNotFailed() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0xCA, 0xFE]))
        let fakes = Fakes()
        fakes.uploadSave.errorForRomId[1] = APIClientError.conflict("slot moved")

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 1, operations: [uploadOp(romId: 1)])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.skippedConflicts == 1)
        #expect(report.failed == 0)
        #expect(report.uploaded == 0)
    }

    // MARK: - Battery upload always uses the fixed file name

    /// The server stamps its own timestamp onto every slot upload's file
    /// name, so a slot upload never matches an existing row by name anyway.
    /// Reusing the server's already-stamped name would just grow a second
    /// timestamp onto it every run, so the upload always goes out under the
    /// same fixed name regardless of what the plan reports for this row.
    @Test func uploadAlwaysUsesTheFixedFileNameEvenWhenTheServerReportsOne() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0xCA, 0xFE]))
        let fakes = Fakes()

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 1,
            operations: [uploadOp(romId: 1, serverFileName: "Zelda [2026-09-15 10:00:00].srm")]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.uploaded == 1)
        #expect(fakes.uploadSave.calls.first?.fileName == BatterySaveFileName.fallback(romId: 1))
    }

    /// No server row exists yet for this ROM (the plan carries no server file
    /// name), so there is nothing to match: fall back to the default name.
    @Test func uploadFallsBackToDefaultFileNameWhenServerHasNoRowYet() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0xCA, 0xFE]))
        let fakes = Fakes()

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 1,
            operations: [uploadOp(romId: 1, serverFileName: nil)]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.uploaded == 1)
        #expect(fakes.uploadSave.calls.first?.fileName == BatterySaveFileName.fallback(romId: 1))
    }

    // MARK: - Battery download is resolved by save id

    /// The plan carries the save's id directly (see `SyncPreviewOperation`),
    /// so the download goes straight to it rather than matching a file name
    /// against a freshly fetched list: two saves for the same ROM can share
    /// a name.
    @Test func downloadResolvedBySaveIdNotFilename() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.downloadSave.dataForId[9] = Data([0x01, 0x02, 0x03])

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: serverTime, saveId: 9)]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.downloaded == 1)
        #expect(fakes.downloadSave.calls.map(\.id) == [9])
        #expect(try store.readBattery(romId: 2) == Data([0x01, 0x02, 0x03]))
    }

    /// A plan entry with no save id (an older server, or one that could not
    /// resolve one) cannot be downloaded at all: there is nothing to fetch.
    @Test func downloadSkippedWhenSaveIdIsMissing() async throws {
        let store = makeStore()
        let fakes = Fakes()

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: Date(), saveId: nil)]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.skipped == 1)
        #expect(report.downloaded == 0)
        #expect(fakes.downloadSave.calls.isEmpty)
    }

    /// A clock-skewed write can make the server's copy look newer even though
    /// its bytes are identical to what is already on disk locally. Content
    /// beats timestamp, using the hash the plan already carries rather than
    /// refetching the save just to compare it.
    @Test func downloadSkipsWhenPlanContentHashMatchesDespiteANewerServerTimestamp() async throws {
        let store = makeStore()
        let data = Data([0xAA, 0xBB])
        try store.writeBattery(romId: 2, data: data)
        let oldLocalTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.setBatteryModifiedAt(romId: 2, date: oldLocalTime)
        let fakes = Fakes()
        let newerServerTime = oldLocalTime.addingTimeInterval(3600)
        let matchingHash = SaveContentHash.of(data)

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: newerServerTime, saveId: 9, serverContentHash: matchingHash)]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.skipped == 1)
        #expect(report.downloaded == 0)
        #expect(fakes.downloadSave.calls.isEmpty)
        #expect(try store.readBattery(romId: 2) == data)
    }

    /// When the plan carries no content hash at all (an older, un-hashed
    /// save), the timestamp comparison is still the only signal available.
    @Test func downloadFallsBackToTimestampComparisonWhenNoContentHashIsAvailable() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 2, data: Data([0xAA]))
        let oldLocalTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.setBatteryModifiedAt(romId: 2, date: oldLocalTime)
        let fakes = Fakes()
        let newerServerTime = oldLocalTime.addingTimeInterval(3600)
        fakes.downloadSave.dataForId[9] = Data([0x01, 0x02, 0x03])

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: newerServerTime, saveId: 9)]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.downloaded == 1)
        #expect(try store.readBattery(romId: 2) == Data([0x01, 0x02, 0x03]))
    }

    /// Writes the downloaded save locally and adopts the server's timestamp,
    /// so a later comparison is not skewed by clock drift after the write.
    @Test func downloadWritesLocallyAndAdoptsTheServerTimestamp() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.downloadSave.dataForId[9] = Data([0x01, 0x02, 0x03])

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: serverTime, saveId: 9)]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.downloaded == 1)
        #expect(try store.readBattery(romId: 2) == Data([0x01, 0x02, 0x03]))
        #expect(store.batteryModifiedAt(romId: 2) == serverTime)
    }

    /// The screen keeps its loaded plan across a leave-and-return, so an
    /// automatic push can have written a newer local battery in the meantime.
    /// The download must not clobber it.
    @Test func downloadSkipsWhenTheLocalCopyIsNewerThanTheServer() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 2, data: Data([0xAA]))
        let newLocalTime = Date(timeIntervalSince1970: 1_750_000_000)
        try store.setBatteryModifiedAt(romId: 2, date: newLocalTime)

        let fakes = Fakes()
        let staleServerTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.downloadSave.dataForId[9] = Data([0x01, 0x02, 0x03])

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 1,
            operations: [downloadOp(romId: 2, serverUpdatedAt: staleServerTime, saveId: 9)]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.skipped == 1)
        #expect(report.downloaded == 0)
        #expect(try store.readBattery(romId: 2) == Data([0xAA]))
        #expect(fakes.downloadSave.calls.isEmpty)
    }

    /// A GBA battery downloaded with mGBA's 16-byte RTC footer must have it
    /// trimmed before being written, or the core silently treats it as empty.
    @Test func downloadTrimsTheRTCFooterOffTheWrittenBattery() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.getDownloadedROM.platformSlugByRomId[2] = "gba"
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.downloadSave.dataForId[9] = Data(repeating: 0x5A, count: 0x20000 + 16)

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: serverTime, saveId: 9)]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.downloaded == 1)
        #expect(try store.readBattery(romId: 2)?.count == 0x20000)
    }

    /// Without a resolvable GBA platform, the trim must not apply, or a
    /// colliding save size on another platform (e.g. an 8192-byte SNES save)
    /// would be corrupted.
    @Test func downloadDoesNotTrimWhenTheROMsPlatformIsNotGBA() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.getDownloadedROM.platformSlugByRomId[2] = "snes"
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.downloadSave.dataForId[9] = Data(repeating: 0x5A, count: 0x2000 + 16)

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: serverTime, saveId: 9)]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.downloaded == 1)
        #expect(try store.readBattery(romId: 2)?.count == 0x2000 + 16)
    }

    /// A blank candidate must never overwrite a real local battery, but the
    /// download is still confirmed so the server stops replanning it.
    @Test func downloadDoesNotOverwriteANonBlankLocalBatteryWithABlankCandidate() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 2, data: Data([0x01, 0x02, 0x03]))
        try store.setBatteryModifiedAt(romId: 2, date: Date(timeIntervalSince1970: 1_000))

        let fakes = Fakes()
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.downloadSave.dataForId[9] = Data(repeating: 0xFF, count: 0x2000)

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: serverTime, saveId: 9)]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.skipped == 1)
        #expect(report.downloaded == 0)
        #expect(try store.readBattery(romId: 2) == Data([0x01, 0x02, 0x03]))
        #expect(fakes.confirmDownload.calls.map(\.id) == [9])
    }

    // MARK: - A download from any non-null slot is a valid battery candidate (issue #208)

    /// A web upload (or any other client's save) can land under a slot other
    /// than "battery" (e.g. "autosave"). Such a row is still a valid download
    /// candidate for this ROM's battery; when it is genuinely newer than the
    /// non-blank local file, it is applied.
    @Test func downloadFromAForeignSlotAppliesWhenGenuinelyNewer() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 2, data: Data([0xAA]))
        let oldLocalTime = Date(timeIntervalSince1970: 1_600_000_000)
        try store.setBatteryModifiedAt(romId: 2, date: oldLocalTime)
        let fakes = Fakes()
        let newerServerTime = oldLocalTime.addingTimeInterval(3600)
        fakes.downloadSave.dataForId[9] = Data([0x01, 0x02, 0x03])

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: newerServerTime, saveId: 9, slot: "autosave")]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.downloaded == 1)
        #expect(fakes.downloadSave.calls.map(\.id) == [9])
        #expect(try store.readBattery(romId: 2) == Data([0x01, 0x02, 0x03]))
    }

    /// A foreign-slot row that is older than a non-blank local battery is not
    /// applied: nothing says this device's own save lost just because another
    /// client also has a row for this ROM.
    @Test func downloadFromAForeignSlotSkipsWhenLocalIsNewerAndNotBlank() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 2, data: Data([0xAA]))
        let localTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.setBatteryModifiedAt(romId: 2, date: localTime)
        let fakes = Fakes()
        let olderServerTime = localTime.addingTimeInterval(-3600)
        fakes.downloadSave.dataForId[9] = Data([0x01, 0x02, 0x03])

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: olderServerTime, saveId: 9, slot: "autosave")]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.skipped == 1)
        #expect(fakes.downloadSave.calls.isEmpty)
        #expect(try store.readBattery(romId: 2) == Data([0xAA]))
    }

    /// A missing local battery never blocks a download from a foreign slot,
    /// which is exactly the web-upload scenario in issue #208: the save
    /// lands under `slot=autosave` and must still be pulled down even though
    /// this device never had a battery file of its own yet.
    @Test func downloadFromAForeignSlotAppliesWhenNoLocalBatteryExists() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.downloadSave.dataForId[9] = Data([0x01, 0x02, 0x03])

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: serverTime, saveId: 9, slot: "autosave")]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.downloaded == 1)
        #expect(try store.readBattery(romId: 2) == Data([0x01, 0x02, 0x03]))
    }

    /// A null slot is archival (pre-slot rows, or rows negotiate already
    /// excludes from pairing) and is never a download candidate, unlike every
    /// other slot.
    @Test func downloadWithNoSlotIsArchivalAndSkipped() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.downloadSave.dataForId[9] = Data([0x01])

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: serverTime, saveId: 9, slot: nil)]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.skipped == 1)
        #expect(fakes.downloadSave.calls.isEmpty)
        #expect(try store.readBattery(romId: 2) == nil)
    }

    /// Reproduces a real server response: one ROM getting a battery upload
    /// alongside download operations for both its "default" and "autosave"
    /// rows from another client. The runner only ever applies the newest of
    /// several same-ROM download candidates, so only one download happens,
    /// the loser dropped silently rather than counted as skipped.
    @Test func realWorldMultiSlotResponseOnlyAppliesTheNewestCandidate() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 159, data: Data([0xAA]))
        let oldLocalTime = Date(timeIntervalSince1970: 1_600_000_000)
        try store.setBatteryModifiedAt(romId: 159, date: oldLocalTime)
        let fakes = Fakes()
        fakes.downloadSave.dataForId[6] = Data([0xDE, 0xAD])
        fakes.downloadSave.dataForId[109] = Data([0xBE, 0xEF])
        let defaultRowTime = oldLocalTime.addingTimeInterval(1800)
        let autosaveRowTime = oldLocalTime.addingTimeInterval(3600)

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 1,
            operations: [
                uploadOp(romId: 159),
                downloadOp(romId: 159, serverUpdatedAt: defaultRowTime, saveId: 6, slot: "default"),
                downloadOp(romId: 159, serverUpdatedAt: autosaveRowTime, saveId: 109, slot: "autosave")
            ]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.downloaded == 1)
        #expect(fakes.downloadSave.calls.map(\.id) == [109])
        #expect(try store.readBattery(romId: 159) == Data([0xBE, 0xEF]))
    }

    // MARK: - Download confirmation

    /// A successful download is followed by a confirmation to the server,
    /// naming this device, so negotiate stops re-planning the same download.
    @Test func downloadSendsConfirmationWithTheDeviceId() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.downloadSave.dataForId[9] = Data([0x01])

        let preview = SyncPreview(
            deviceId: "device-7", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: serverTime, saveId: 9)]
        )
        _ = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(fakes.confirmDownload.calls.count == 1)
        #expect(fakes.confirmDownload.calls.first?.id == 9)
        #expect(fakes.confirmDownload.calls.first?.deviceId == "device-7")
    }

    /// The confirmation is best-effort bookkeeping: a failure there never
    /// undoes the download that already succeeded and was already written.
    @Test func failedConfirmationStillCountsTheDownloadAsSuccessful() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.downloadSave.dataForId[9] = Data([0x01])
        fakes.confirmDownload.error = URLError(.notConnectedToInternet)

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 0,
            operations: [downloadOp(romId: 2, serverUpdatedAt: serverTime, saveId: 9)]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.downloaded == 1)
        #expect(report.failed == 0)
        #expect(try store.readBattery(romId: 2) == Data([0x01]))
    }

    // MARK: - Conflicts

    /// Conflicts are only counted, never acted on: neither side can be
    /// preferred automatically.
    @Test func conflictsAreSkippedAndOnlyCounted() async throws {
        let store = makeStore()
        let fakes = Fakes()

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [conflictOp(romId: 3)])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.skippedConflicts == 1)
        #expect(report.uploaded == 0)
        #expect(report.downloaded == 0)
        #expect(fakes.uploadSave.calls.isEmpty)
    }

    // MARK: - One failure does not abort the run

    @Test func oneUploadsFailureDoesNotStopTheOthers() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 10, data: Data([0xAA]))
        try store.writeBattery(romId: 11, data: Data([0xBB]))
        let fakes = Fakes()
        fakes.uploadSave.errorForRomId[10] = URLError(.timedOut)

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 2,
            operations: [uploadOp(romId: 10), uploadOp(romId: 11)]
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.failed == 1)
        #expect(report.uploaded == 1)
        #expect(report.errors.count == 1)
        #expect(fakes.uploadSave.calls.map(\.romId) == [11])
    }

    // MARK: - Save states

    /// Negotiate never plans states (see SyncPreviewUseCase), so this is the
    /// only path that ever syncs them: a state this device has and the server
    /// does not is uploaded under its own slot.
    @Test func stateSyncUploadsALocalOnlyState() async throws {
        let store = makeStore()
        try store.writeState(romId: 5, slot: 0, data: Data([0x10]))
        let fakes = Fakes()

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.uploaded == 1)
        #expect(fakes.uploadState.calls.count == 1)
        #expect(fakes.uploadState.calls.first?.romId == 5)
    }

    /// `stateRomIds` scopes the whole states pass: a ROM this device holds a
    /// local-only state for is skipped entirely when it is not in the list.
    @Test func stateSyncOnlyChecksTheGivenRomIdsWhenScoped() async throws {
        let store = makeStore()
        try store.writeState(romId: 5, slot: 0, data: Data([0x10]))
        try store.writeState(romId: 6, slot: 0, data: Data([0x11]))
        let fakes = Fakes()

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: [6])

        #expect(report.uploaded == 1)
        #expect(fakes.uploadState.calls.map(\.romId) == [6])
    }

    /// A state the server has and this device does not is downloaded into the
    /// same slot the server reports it under.
    @Test func stateSyncDownloadsAServerOnlyState() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.listStates.statesByRomId[6] = [
            FakeListServerStatesUseCase.makeSchema(id: 30, romId: 6, fileName: "slot0.state", updatedAt: serverTime)
        ]
        fakes.downloadState.dataForId[30] = Data([0x20, 0x21])
        // The runner still needs a reason to look at ROM 6 at all: a local
        // battery file is enough to put it in listRomIds() without also
        // creating a local state.
        try store.writeBattery(romId: 6, data: Data([0x01]))

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.downloaded == 1)
        #expect(fakes.downloadState.requestedIds == [30])
        #expect(try store.readState(romId: 6, slot: 0) == Data([0x20, 0x21]))
    }

    // MARK: - Save states, both sides already exist

    /// The device's copy is newer than the server's for the same slot, and
    /// the server row actually carries that slot's own name (`slot0.state`),
    /// so overwriting it by id is safe: the plan updates the exact row it
    /// means to, not a state that only happens to sit in that slot this run.
    @Test func stateSyncUploadsToTheKnownServerIdWhenLocalIsNewerAndTheServerNameMatchesTheSlot() async throws {
        let store = makeStore()
        try store.writeState(romId: 5, slot: 0, data: Data([0xAA]))
        let localTime = Date(timeIntervalSince1970: 1_700_003_600)
        try store.setStateModifiedAt(romId: 5, slot: 0, date: localTime)
        let fakes = Fakes()
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.listStates.statesByRomId[5] = [
            FakeListServerStatesUseCase.makeSchema(id: 30, romId: 5, fileName: "slot0.state", updatedAt: serverTime)
        ]
        // No baseline exists yet (a migration from before baselines existed),
        // so the runner has to fetch the server's bytes to compare before it
        // can trust the "local is newer" call.
        fakes.downloadState.dataForId[30] = Data([0xBB])

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.uploaded == 1)
        #expect(fakes.updateState.calls.count == 1)
        #expect(fakes.updateState.calls.first?.id == 30)
        #expect(fakes.updateState.calls.first?.fileData == Data([0xAA]))
        #expect(fakes.uploadState.calls.isEmpty)
    }

    /// The server's copy is newer, so it replaces the local state, regardless
    /// of naming: downloading never risks overwriting the wrong server row,
    /// only local disk.
    @Test func stateSyncDownloadsAndOverwritesTheLocalStateWhenServerIsNewer() async throws {
        let store = makeStore()
        try store.writeState(romId: 5, slot: 0, data: Data([0xAA]))
        let localTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.setStateModifiedAt(romId: 5, slot: 0, date: localTime)
        let fakes = Fakes()
        let serverTime = Date(timeIntervalSince1970: 1_700_003_600)
        fakes.listStates.statesByRomId[5] = [
            FakeListServerStatesUseCase.makeSchema(id: 30, romId: 5, fileName: "slot0.state", updatedAt: serverTime)
        ]
        fakes.downloadState.dataForId[30] = Data([0xBB])

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.downloaded == 1)
        #expect(try store.readState(romId: 5, slot: 0) == Data([0xBB]))
        #expect(fakes.updateState.calls.isEmpty)
    }

    /// Identical timestamps on both sides mean nothing changed since the last
    /// sync: no upload, no download. With no baseline yet, the runner still
    /// has to fetch the server's bytes once to be sure, but once they turn
    /// out identical it only records a baseline, it does not transfer anything.
    @Test func stateSyncTakesNoActionWhenBothSidesShareTheSameTimestamp() async throws {
        let store = makeStore()
        try store.writeState(romId: 5, slot: 0, data: Data([0xAA]))
        let sharedTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.setStateModifiedAt(romId: 5, slot: 0, date: sharedTime)
        let fakes = Fakes()
        fakes.listStates.statesByRomId[5] = [
            FakeListServerStatesUseCase.makeSchema(id: 30, romId: 5, fileName: "slot0.state", updatedAt: sharedTime)
        ]
        fakes.downloadState.dataForId[30] = Data([0xAA])

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.uploaded == 0)
        #expect(report.downloaded == 0)
        #expect(report.failed == 0)
        #expect(fakes.updateState.calls.isEmpty)
        #expect(fakes.downloadState.requestedIds == [30])
    }

    /// The update call itself can fail (network, server-side conflict, ...);
    /// that must surface honestly as a failure in the report, not be silently
    /// dropped or miscounted as a success.
    @Test func stateSyncReportsAFailureWhenTheServerUpdateCallFails() async throws {
        let store = makeStore()
        try store.writeState(romId: 5, slot: 0, data: Data([0xAA]))
        let localTime = Date(timeIntervalSince1970: 1_700_003_600)
        try store.setStateModifiedAt(romId: 5, slot: 0, date: localTime)
        let fakes = Fakes()
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.listStates.statesByRomId[5] = [
            FakeListServerStatesUseCase.makeSchema(id: 30, romId: 5, fileName: "slot0.state", updatedAt: serverTime)
        ]
        fakes.downloadState.dataForId[30] = Data([0xBB])
        fakes.updateState.errorForId[30] = URLError(.timedOut)

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.failed == 1)
        #expect(report.uploaded == 0)
        #expect(report.errors.count == 1)
    }

    /// A state a RomM 5.5 sync channel holds is counted as failed, with the reason.
    @Test func stateSyncReportsAStateHeldBySyncChannel() async throws {
        let store = makeStore()
        try store.writeState(romId: 5, slot: 0, data: Data([0xAA]))
        try store.setStateModifiedAt(romId: 5, slot: 0, date: Date(timeIntervalSince1970: 1_700_003_600))
        let fakes = Fakes()
        fakes.listStates.statesByRomId[5] = [
            FakeListServerStatesUseCase.makeSchema(
                id: 30, romId: 5, fileName: "slot0.state", updatedAt: Date(timeIntervalSince1970: 1_700_000_000)
            )
        ]
        fakes.downloadState.dataForId[30] = Data([0xBB])
        fakes.updateState.errorForId[30] = APIClientError.conflict("belongs to a sync channel")

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.failed == 1)
        #expect(report.errors.first?.contains(StateSyncCoordinator.heldBySyncChannelReason) == true)
    }

    /// A server state with no recognisable `slotN.state` name (e.g. uploaded
    /// from the RomM web UI) only ever lands in a slot by a synthetic,
    /// order-dependent assignment. Even though this device's copy is newer,
    /// overwriting that row by id is unsafe: the same slot can name a
    /// different server state on the next run. The runner must leave it
    /// alone rather than PUT over it.
    @Test func stateSyncNeverOverwritesAnUnnamedServerStateEvenWhenLocalIsNewer() async throws {
        let store = makeStore()
        try store.writeState(romId: 5, slot: 0, data: Data([0xAA]))
        let localTime = Date(timeIntervalSince1970: 1_700_003_600)
        try store.setStateModifiedAt(romId: 5, slot: 0, date: localTime)
        let fakes = Fakes()
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.listStates.statesByRomId[5] = [
            FakeListServerStatesUseCase.makeSchema(
                id: 30, romId: 5, fileName: "Chrono Trigger [2026-05-06].state", updatedAt: serverTime
            )
        ]
        fakes.downloadState.dataForId[30] = Data([0xBB])

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(fakes.updateState.calls.isEmpty)
        #expect(fakes.uploadState.calls.isEmpty)
        #expect(report.uploaded == 0)
        #expect(report.downloaded == 0)
        #expect(report.failed == 0)
    }

    /// The naming guard only blocks the *overwrite* direction. A newer,
    /// unnamed server state is still downloaded normally.
    @Test func stateSyncStillDownloadsAnUnnamedServerStateWhenItIsNewer() async throws {
        let store = makeStore()
        try store.writeState(romId: 5, slot: 0, data: Data([0xAA]))
        let localTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.setStateModifiedAt(romId: 5, slot: 0, date: localTime)
        let fakes = Fakes()
        let serverTime = Date(timeIntervalSince1970: 1_700_003_600)
        fakes.listStates.statesByRomId[5] = [
            FakeListServerStatesUseCase.makeSchema(
                id: 30, romId: 5, fileName: "Chrono Trigger [2026-05-06].state", updatedAt: serverTime
            )
        ]
        fakes.downloadState.dataForId[30] = Data([0xCC])

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.downloaded == 1)
        #expect(try store.readState(romId: 5, slot: 0) == Data([0xCC]))
    }

    // MARK: - Save states, baseline-driven regression coverage

    /// The real bug report: a state saved locally after the last sync, whose
    /// fire-and-forget push never reached the server (app closed, network
    /// hiccup, ...), while something unrelated later touched the server row
    /// and bumped its `updated_at` without changing its bytes. A
    /// timestamp-only compare would call the server "newer" and clobber the
    /// newer local save with the stale server content; the baseline must
    /// keep the local bytes and push them instead.
    @Test func stateSyncKeepsANeverPushedLocalSaveWhenTheServerRowIsOnlyTouched() async throws {
        let store = makeStore()
        let oldContent = Data([0x01])
        let baselineTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.writeStateBaseline(romId: 5, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: baselineTime, contentHash: SaveContentHash.of(oldContent)
        ))
        try store.writeState(romId: 5, slot: 0, data: Data([0xAA]))
        try store.setStateModifiedAt(romId: 5, slot: 0, date: baselineTime.addingTimeInterval(60))
        let fakes = Fakes()
        // The row itself is untouched content-wise, but its timestamp moved
        // further ahead than the never-pushed local save's own mtime.
        fakes.listStates.statesByRomId[5] = [
            FakeListServerStatesUseCase.makeSchema(id: 30, romId: 5, fileName: "slot0.state", updatedAt: baselineTime.addingTimeInterval(3_600))
        ]
        fakes.downloadState.dataForId[30] = oldContent

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.uploaded == 1)
        #expect(fakes.updateState.calls.first?.fileData == Data([0xAA]))
        #expect(try store.readState(romId: 5, slot: 0) == Data([0xAA]))
    }

    /// A genuine two-sided-looking case that really is just the server
    /// having moved on (another device saved a real, different state): the
    /// download must still happen, and the slot it overwrites must be
    /// recoverable through undo.
    @Test func stateSyncDownloadsAGenuinelyNewerServerStateAndBacksUpForUndo() async throws {
        let store = makeStore()
        let oldContent = Data([0xAA])
        let baselineTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.writeState(romId: 5, slot: 0, data: oldContent)
        try store.setStateModifiedAt(romId: 5, slot: 0, date: baselineTime)
        try store.writeStateBaseline(romId: 5, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: baselineTime, contentHash: SaveContentHash.of(oldContent)
        ))
        let fakes = Fakes()
        let newContent = Data([0xBB])
        fakes.listStates.statesByRomId[5] = [
            FakeListServerStatesUseCase.makeSchema(id: 30, romId: 5, fileName: "slot0.state", updatedAt: baselineTime.addingTimeInterval(3_600))
        ]
        fakes.downloadState.dataForId[30] = newContent

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.downloaded == 1)
        #expect(try store.readState(romId: 5, slot: 0) == newContent)
        #expect(store.hasUndoSave(romId: 5, slot: 0))
    }

    /// Migration case: no baseline exists yet (the feature just shipped),
    /// but local and server already hold identical bytes. Nothing should
    /// transfer, only the baseline gets recorded so future runs can take the
    /// fast, no-fetch path.
    @Test func stateSyncRecordsBaselineWithoutTransferringWhenMigratingWithIdenticalContent() async throws {
        let store = makeStore()
        let content = Data([0xAA])
        try store.writeState(romId: 5, slot: 0, data: content)
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        let fakes = Fakes()
        fakes.listStates.statesByRomId[5] = [
            FakeListServerStatesUseCase.makeSchema(id: 30, romId: 5, fileName: "slot0.state", updatedAt: serverTime)
        ]
        fakes.downloadState.dataForId[30] = content

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.uploaded == 0)
        #expect(report.downloaded == 0)
        #expect(fakes.updateState.calls.isEmpty)
        #expect(fakes.uploadState.calls.isEmpty)
        let baseline = try store.readStateBaseline(romId: 5, slot: 0)
        #expect(baseline?.serverId == 30)
        #expect(baseline?.contentHash == SaveContentHash.of(content))
    }

    // MARK: - External emulator apps

    /// Reads through the folder store's grant, and only uploads when the file
    /// is newer than what the server already holds for that ROM. Still needs
    /// `listServerSavesUseCase` for this freshness gate, unlike battery sync.
    @Test func uploadsAnExternalFileOnlyWhenNewerThanTheServerSave() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExternalFolder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fakes.folderStore.grantsByEmulator[.retroarch] = folder

        let staleServerTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.listSaves.savesByRomId[20] = [FakeUploadSaveUseCase.makeSchema(id: 1, romId: 20, fileName: "a.srm", updatedAt: staleServerTime)]
        fakes.listSaves.savesByRomId[21] = [FakeUploadSaveUseCase.makeSchema(id: 2, romId: 21, fileName: "b.srm", updatedAt: staleServerTime)]

        let olderFile = folder.appendingPathComponent("older.srm")
        let newerFile = folder.appendingPathComponent("newer.srm")
        try Data([0x01]).write(to: olderFile)
        try Data([0x02]).write(to: newerFile)

        let scans: [ExternalEmulatorID: ExternalSaveScan] = [
            .retroarch: ExternalSaveScan(
                emulator: .retroarch,
                matched: [
                    ExternalSaveFile(
                        candidate: ExternalSaveCandidate(
                            url: olderFile, fileName: "older.srm",
                            sizeBytes: 1, modifiedAt: staleServerTime.addingTimeInterval(-3600)
                        ),
                        romId: 20
                    ),
                    ExternalSaveFile(
                        candidate: ExternalSaveCandidate(
                            url: newerFile, fileName: "newer.srm",
                            sizeBytes: 1, modifiedAt: staleServerTime.addingTimeInterval(3600)
                        ),
                        romId: 21
                    )
                ],
                unmatchedFileNames: [],
                isStale: false
            )
        ]

        let preview = SyncPreview(deviceId: "device-3", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: scans, stateRomIds: nil)

        #expect(report.uploaded == 1)
        #expect(fakes.uploadSave.calls.count == 1)
        #expect(fakes.uploadSave.calls.first?.romId == 21)
        #expect(fakes.uploadSave.calls.first?.slot == SaveSlot.battery)
        #expect(fakes.uploadSave.calls.first?.emulator == ExternalEmulatorID.retroarch.rawValue)
        #expect(fakes.uploadSave.calls.first?.deviceId == "device-3")
        #expect(fakes.uploadSave.calls.first?.autocleanup == true)
        // Same reason as the battery upload: this file already beat everything
        // the server holds, so the guard would only refuse a decided upload.
        #expect(fakes.uploadSave.calls.first?.overwrite == true)
        // The overview's row for this app reads its share of the run from here.
        #expect(report.externalApps[.retroarch] == SaveSyncReport.ExternalAppOutcome(uploaded: 1))
    }

    /// An app whose files are all already on the server still gets an entry,
    /// otherwise its row could not tell "nothing to do" apart from an app the
    /// run never looked at.
    @Test func anExternalAppWithNothingToUploadStillGetsAnEntry() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExternalFolder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fakes.folderStore.grantsByEmulator[.retroarch] = folder

        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.listSaves.savesByRomId[40] = [FakeUploadSaveUseCase.makeSchema(id: 1, romId: 40, fileName: "a.srm", updatedAt: serverTime)]

        let file = folder.appendingPathComponent("a.srm")
        try Data([0x01]).write(to: file)

        let scans: [ExternalEmulatorID: ExternalSaveScan] = [
            .retroarch: ExternalSaveScan(
                emulator: .retroarch,
                matched: [ExternalSaveFile(
                    candidate: ExternalSaveCandidate(
                        url: file, fileName: "a.srm", sizeBytes: 1,
                        modifiedAt: serverTime.addingTimeInterval(-3600)
                    ),
                    romId: 40
                )],
                unmatchedFileNames: [],
                isStale: false
            )
        ]

        let preview = SyncPreview(deviceId: "device-4", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: scans, stateRomIds: nil)

        #expect(fakes.uploadSave.calls.isEmpty)
        #expect(report.externalApps[.retroarch] == SaveSyncReport.ExternalAppOutcome())
    }

    /// External saves were never part of the negotiated plan, so unlike a
    /// battery upload this must never carry the session id negotiate opened,
    /// even though the run itself does have one.
    @Test func externalUploadSendsNoSessionIdButKeepsDeviceIdAndAutocleanup() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExternalFolder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fakes.folderStore.grantsByEmulator[.retroarch] = folder

        let file = folder.appendingPathComponent("a.srm")
        try Data([0x01]).write(to: file)

        let scans: [ExternalEmulatorID: ExternalSaveScan] = [
            .retroarch: ExternalSaveScan(
                emulator: .retroarch,
                matched: [ExternalSaveFile(
                    candidate: ExternalSaveCandidate(url: file, fileName: "a.srm", sizeBytes: 1, modifiedAt: Date()),
                    romId: 30
                )],
                unmatchedFileNames: [],
                isStale: false
            )
        ]

        let preview = SyncPreview(deviceId: "device-9", reportedSaveCount: 0, operations: [], sessionId: "session-1")
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: scans, stateRomIds: nil)

        #expect(report.uploaded == 1)
        #expect(fakes.uploadSave.calls.first?.sessionId == nil)
        #expect(fakes.uploadSave.calls.first?.deviceId == "device-9")
        #expect(fakes.uploadSave.calls.first?.autocleanup == true)
    }

    /// Several matched files can point at the same ROM (across one app's
    /// folder, or even different apps). The server save list for that ROM is
    /// only fetched once per run, not once per matched file.
    @Test func externalUploadsFetchTheServerSaveListOnlyOncePerRom() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExternalFolder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fakes.folderStore.grantsByEmulator[.retroarch] = folder

        let staleServerTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.listSaves.savesByRomId[40] = [FakeUploadSaveUseCase.makeSchema(id: 1, romId: 40, fileName: "a.srm", updatedAt: staleServerTime)]

        let fileA = folder.appendingPathComponent("a.srm")
        let fileB = folder.appendingPathComponent("b.srm")
        try Data([0x01]).write(to: fileA)
        try Data([0x02]).write(to: fileB)

        let scans: [ExternalEmulatorID: ExternalSaveScan] = [
            .retroarch: ExternalSaveScan(
                emulator: .retroarch,
                matched: [
                    ExternalSaveFile(
                        candidate: ExternalSaveCandidate(url: fileA, fileName: "a.srm", sizeBytes: 1, modifiedAt: staleServerTime.addingTimeInterval(3600)),
                        romId: 40
                    ),
                    ExternalSaveFile(
                        candidate: ExternalSaveCandidate(url: fileB, fileName: "b.srm", sizeBytes: 1, modifiedAt: staleServerTime.addingTimeInterval(3600)),
                        romId: 40
                    )
                ],
                unmatchedFileNames: [],
                isStale: false
            )
        ]

        let preview = SyncPreview(deviceId: "device-9", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: scans, stateRomIds: nil)

        #expect(report.uploaded == 2)
        #expect(fakes.listSaves.requestedRomIds == [40])
    }

    /// The same 409 handling battery uploads get applies here too: the check
    /// sits right after the upload call itself, regardless of which path
    /// triggered it.
    @Test func externalUploadConflictLandsInSkippedConflictsNotFailed() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExternalFolder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fakes.folderStore.grantsByEmulator[.retroarch] = folder
        fakes.uploadSave.errorForRomId[50] = APIClientError.conflict("slot moved")

        let file = folder.appendingPathComponent("a.srm")
        try Data([0x01]).write(to: file)

        let scans: [ExternalEmulatorID: ExternalSaveScan] = [
            .retroarch: ExternalSaveScan(
                emulator: .retroarch,
                matched: [ExternalSaveFile(
                    candidate: ExternalSaveCandidate(url: file, fileName: "a.srm", sizeBytes: 1, modifiedAt: Date()),
                    romId: 50
                )],
                unmatchedFileNames: [],
                isStale: false
            )
        ]

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: scans, stateRomIds: nil)

        #expect(report.skippedConflicts == 1)
        #expect(report.failed == 0)
        #expect(report.uploaded == 0)
        // The app's own row has to say so too, otherwise a refused save reads
        // as "Up to date" there while the summary reports a conflict.
        #expect(report.externalApps[.retroarch] == SaveSyncReport.ExternalAppOutcome(conflicts: 1))
    }

    /// A matched file can vanish between the scan and the run (the external
    /// app deletes or renames it, its folder unmounts, ...): reading it inside
    /// the security scope then throws. That must fail cleanly for just this
    /// file, without stopping the rest of the run.
    @Test func externalUploadReadFailureIsReportedAsFailureWithoutAbortingTheRun() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExternalFolder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fakes.folderStore.grantsByEmulator[.retroarch] = folder

        let missingFile = folder.appendingPathComponent("gone.srm")
        let okFile = folder.appendingPathComponent("b.srm")
        try Data([0x02]).write(to: okFile)
        // `missingFile` is never written, so `Data(contentsOf:)` throws when
        // the runner tries to read it.

        let scans: [ExternalEmulatorID: ExternalSaveScan] = [
            .retroarch: ExternalSaveScan(
                emulator: .retroarch,
                matched: [
                    ExternalSaveFile(
                        candidate: ExternalSaveCandidate(url: missingFile, fileName: "gone.srm", sizeBytes: 1, modifiedAt: Date()),
                        romId: 60
                    ),
                    ExternalSaveFile(
                        candidate: ExternalSaveCandidate(url: okFile, fileName: "b.srm", sizeBytes: 1, modifiedAt: Date()),
                        romId: 61
                    )
                ],
                unmatchedFileNames: [],
                isStale: false
            )
        ]

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: scans, stateRomIds: nil)

        #expect(report.failed == 1)
        #expect(report.uploaded == 1)
        #expect(fakes.uploadSave.calls.map(\.romId) == [61])
    }

    // MARK: - Save states, server listing failures

    /// Every ROM this device holds anything for is checked for states each
    /// run, including one this device only ever wrote a battery save for (see
    /// `run`'s `listRomIds` loop). When listing that ROM's server states then
    /// fails, there is no local state to protect, so the failure is dropped
    /// rather than surfaced.
    @Test func stateSyncDropsTheFailureSilentlyWhenThisDeviceHasNoLocalStatesForThatRom() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 70, data: Data([0x01]))
        let fakes = Fakes()
        fakes.listStates.errorForRomId[70] = URLError(.notConnectedToInternet)

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.failed == 0)
        #expect(report.errors.isEmpty)
    }

    /// The same listing failure, but for a ROM this device does hold a local
    /// state for: now there is something that could silently fall out of
    /// sync, so it must show up as one failed outcome instead of being
    /// dropped.
    @Test func stateSyncReportsOneFailureWhenThisDeviceHasALocalStateForThatRom() async throws {
        let store = makeStore()
        try store.writeState(romId: 71, slot: 0, data: Data([0x02]))
        let fakes = Fakes()
        fakes.listStates.errorForRomId[71] = URLError(.notConnectedToInternet)

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 0, operations: [])
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.failed == 1)
        #expect(report.errors.count == 1)
        #expect(fakes.uploadState.calls.isEmpty)
    }

    // MARK: - Sync session bookkeeping

    /// Closing the session is the server's own bookkeeping (see
    /// `CompleteSyncSessionUseCase`), done once at the end of the run with
    /// the totals this run actually produced.
    @Test func sessionIsCompletedWithTheRunsCountersAtTheEnd() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0xCA]))
        try store.writeBattery(romId: 2, data: Data([0xFE]))
        let fakes = Fakes()
        fakes.uploadSave.errorForRomId[2] = URLError(.timedOut)

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 2,
            operations: [uploadOp(romId: 1), uploadOp(romId: 2)],
            sessionId: "session-1"
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(fakes.completeSession.calls.count == 1)
        #expect(fakes.completeSession.calls.first?.sessionId == "session-1")
        #expect(fakes.completeSession.calls.first?.operationsCompleted == report.uploaded + report.downloaded)
        #expect(fakes.completeSession.calls.first?.operationsFailed == report.failed)
    }

    /// States (never part of the negotiate plan, see `SyncPreviewUseCase`)
    /// and external-app uploads (never negotiated at all) still show up in
    /// the returned `SaveSyncReport`, but must not inflate the count reported
    /// back to the session negotiate opened: that count is only the
    /// negotiated battery uploads/downloads this run actually carried out.
    @Test func sessionCompletionCountsOnlyNegotiatedBatteryOperations() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0xCA]))
        // A local-only state for a different ROM: not part of the plan, but
        // still picked up and uploaded by the unconditional state sync.
        try store.writeState(romId: 5, slot: 0, data: Data([0x10]))
        let fakes = Fakes()

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExternalFolder-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        fakes.folderStore.grantsByEmulator[.retroarch] = folder
        let externalFile = folder.appendingPathComponent("a.srm")
        try Data([0x01]).write(to: externalFile)
        let scans: [ExternalEmulatorID: ExternalSaveScan] = [
            .retroarch: ExternalSaveScan(
                emulator: .retroarch,
                matched: [ExternalSaveFile(
                    candidate: ExternalSaveCandidate(url: externalFile, fileName: "a.srm", sizeBytes: 1, modifiedAt: Date()),
                    romId: 99
                )],
                unmatchedFileNames: [],
                isStale: false
            )
        ]

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 1,
            operations: [uploadOp(romId: 1)],
            sessionId: "session-1"
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: scans, stateRomIds: nil)

        // The report itself does count everything: 1 battery upload, 1 state
        // upload, 1 external upload.
        #expect(report.uploaded == 3)
        // But the session only ever heard about the one negotiated op.
        #expect(fakes.completeSession.calls.count == 1)
        #expect(fakes.completeSession.calls.first?.operationsCompleted == 1)
        #expect(fakes.completeSession.calls.first?.operationsFailed == 0)
    }

    /// A server too old to open a session (see `SyncPreview.sessionId`) never
    /// gets a completion call: there is nothing to close.
    @Test func sessionIsNotCompletedWhenThePreviewCarriesNoSessionId() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0xCA]))
        let fakes = Fakes()

        let preview = SyncPreview(deviceId: "d1", reportedSaveCount: 1, operations: [uploadOp(romId: 1)])
        _ = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(fakes.completeSession.calls.isEmpty)
    }

    /// Closing the session is only the server's own bookkeeping (see the
    /// `run` doc comment), done after the report is already final. A hiccup
    /// there must not turn an otherwise successful run into a failed one.
    @Test func sessionCompletionFailureDoesNotAffectTheReport() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0xCA]))
        let fakes = Fakes()
        fakes.completeSession.error = URLError(.notConnectedToInternet)

        let preview = SyncPreview(
            deviceId: "d1", reportedSaveCount: 1,
            operations: [uploadOp(romId: 1)],
            sessionId: "session-1"
        )
        let report = await makeRunner(store: store, fakes: fakes).run(preview: preview, externalScans: [:], stateRomIds: nil)

        #expect(report.uploaded == 1)
        #expect(report.failed == 0)
        #expect(fakes.completeSession.calls.count == 1)
    }
}
