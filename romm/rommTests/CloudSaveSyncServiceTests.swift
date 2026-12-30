import Testing
import Foundation
@testable import romm

// MARK: - Fakes

private final class FakeCloudSaveSyncSettings: PCloudSaveSyncSettings, @unchecked Sendable {
    var isEnabled: Bool
    init(isEnabled: Bool = true) { self.isEnabled = isEnabled }
}

private final class FakeRecordSyncUseCase: PRecordSyncUseCase, @unchecked Sendable {
    private(set) var calls: [(romId: Int, trigger: SyncTrigger)] = []
    func execute(romId: Int, trigger: SyncTrigger) {
        calls.append((romId, trigger))
    }
}

private final class FakeRecordSaveSyncRunUseCase: PRecordSaveSyncRunUseCase, @unchecked Sendable {
    private(set) var outcomes: [SaveSyncOutcome] = []
    func execute(_ outcome: SaveSyncOutcome) { outcomes.append(outcome) }
}

private final class FakeSyncDeviceRepository: PSyncDeviceRepository, @unchecked Sendable {
    var deviceIdToReturn: String?
    var snapshotSyncAvailableToReturn = false
    func syncAPIAvailability() async -> SyncAPIAvailability { .available }
    func snapshotSyncAvailable() async -> Bool { snapshotSyncAvailableToReturn }
    func deviceId() async -> String? { deviceIdToReturn }
    func forgetDevice() { deviceIdToReturn = nil }
    func completeSyncSession(sessionId: String, operationsCompleted: Int, operationsFailed: Int) async throws {}
}

/// Fails negotiate outright, so `pullBeforeLaunch` falls back to the legacy
/// list-based battery pull. `StubRommAPIClient` traps on every unstubbed
/// call, so only what a scenario needs is ever overridden.
private final class NegotiateFailingAPIClient: StubRommAPIClient, @unchecked Sendable {
    override func negotiateSync(_ body: SyncNegotiateRequest) async throws -> SyncNegotiateResponse {
        throw URLError(.badServerResponse)
    }
}

/// Succeeds negotiate with one canned response (or a closure) per call, so
/// `pullBeforeLaunch` and a following `pushBatteryAsync` each get their own
/// answer. The last entry repeats once the queue is exhausted, so a test that
/// only cares about the first call doesn't have to stub the second too.
private final class NegotiateStubAPIClient: StubRommAPIClient, @unchecked Sendable {
    private let calls: [() throws -> SyncNegotiateResponse]
    private(set) var requests: [SyncNegotiateRequest] = []

    init(calls: [() throws -> SyncNegotiateResponse]) { self.calls = calls }
    convenience init(response: SyncNegotiateResponse) { self.init(calls: [{ response }]) }
    convenience init(responses: [SyncNegotiateResponse]) {
        self.init(calls: responses.map { response in { response } })
    }

    override func negotiateSync(_ body: SyncNegotiateRequest) async throws -> SyncNegotiateResponse {
        requests.append(body)
        let index = min(requests.count - 1, calls.count - 1)
        return try calls[index]()
    }

    var requestedRomIds: [[Int]?] { requests.map { $0.romIds } }
}

/// `SyncNegotiateResponse`/`SyncOperationSchema` only expose a decoding
/// initialiser (mirroring the server's actual response shape), so a canned
/// response has to go through the decoder rather than a memberwise init.
private func makeNegotiateResponse(operations: [[String: Any]]) -> SyncNegotiateResponse {
    let payload: [String: Any] = [
        "session_id": 1,
        "operations": operations,
        "total_upload": 0,
        "total_download": 0,
        "total_conflict": 0,
        "total_no_op": operations.count
    ]
    let data = try! JSONSerialization.data(withJSONObject: payload)
    return try! JSONDecoder().decode(SyncNegotiateResponse.self, from: data)
}

private func negotiateOperationJSON(
    action: SyncAction, romId: Int, fileName: String, saveId: Int? = nil, slot: String? = nil,
    serverUpdatedAt: Date? = nil
) -> [String: Any] {
    var json: [String: Any] = ["action": action.rawValue, "rom_id": romId, "file_name": fileName]
    if let saveId { json["save_id"] = saveId }
    if let slot { json["slot"] = slot }
    if let serverUpdatedAt { json["server_updated_at"] = ISO8601DateFormatter().string(from: serverUpdatedAt) }
    return json
}

private final class FakeListServerSavesUseCase: PListServerSavesUseCase, @unchecked Sendable {
    var savesByRomId: [Int: [SaveSchema]] = [:]
    var error: Error?
    private(set) var requestedRomIds: [Int] = []

    func execute(romId: Int) async throws -> [SaveSchema] {
        requestedRomIds.append(romId)
        if let error { throw error }
        return savesByRomId[romId] ?? []
    }

    static func makeSchema(id: Int, romId: Int, fileName: String, updatedAt: Date = Date()) -> SaveSchema {
        SaveSchema(
            id: id, romId: romId, userId: 1, fileName: fileName, fileNameNoTags: fileName,
            fileNameNoExt: fileName, fileExtension: "sav", filePath: "", fileSizeBytes: 0,
            fullPath: "", downloadPath: "", missingFromFs: false, createdAt: updatedAt,
            updatedAt: updatedAt, emulator: nil, screenshot: nil
        )
    }
}

private final class FakeUploadSaveUseCase: PUploadSaveUseCase, @unchecked Sendable {
    var error: Error?
    private(set) var calls: [(romId: Int, emulator: String?, slot: String?, deviceId: String?, sessionId: String?, autocleanup: Bool?, overwrite: Bool?, fileName: String, fileData: Data)] = []
    private var nextId = 500

    func execute(romId: Int, emulator: String?, slot: String?, deviceId: String?, sessionId: String?, autocleanup: Bool?, overwrite: Bool?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> SaveSchema {
        if let error { throw error }
        calls.append((romId, emulator, slot, deviceId, sessionId, autocleanup, overwrite, fileName, fileData))
        nextId += 1
        return FakeListServerSavesUseCase.makeSchema(id: nextId, romId: romId, fileName: fileName)
    }
}

private final class FakeUpdateSaveUseCase: PUpdateSaveUseCase, @unchecked Sendable {
    var error: Error?
    private(set) var calls: [(id: Int, emulator: String?, deviceId: String?, fileName: String, fileData: Data)] = []

    func execute(id: Int, emulator: String?, deviceId: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> SaveSchema {
        calls.append((id, emulator, deviceId, fileName, fileData))
        if let error { throw error }
        return FakeListServerSavesUseCase.makeSchema(id: id, romId: 0, fileName: fileName)
    }
}

private final class FakeDownloadSaveUseCase: PDownloadSaveUseCase, @unchecked Sendable {
    var dataForId: [Int: Data] = [:]
    private(set) var calls: [(id: Int, deviceId: String?, sessionId: String?)] = []

    func execute(id: Int, deviceId: String?, sessionId: String?) async throws -> Data {
        calls.append((id, deviceId, sessionId))
        guard let data = dataForId[id] else { throw URLError(.fileDoesNotExist) }
        return data
    }
}

private final class FakeConfirmSaveDownloadUseCase: PConfirmSaveDownloadUseCase, @unchecked Sendable {
    var error: Error?
    private(set) var calls: [(id: Int, deviceId: String)] = []

    func execute(id: Int, deviceId: String) async throws -> SaveSchema {
        calls.append((id, deviceId))
        if let error { throw error }
        return FakeListServerSavesUseCase.makeSchema(id: id, romId: 0, fileName: "battery.sav")
    }
}

private final class FakeListServerStatesUseCase: PListServerStatesUseCase, @unchecked Sendable {
    var statesByRomId: [Int: [StateSchema]] = [:]

    func execute(romId: Int) async throws -> [StateSchema] {
        statesByRomId[romId] ?? []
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

private final class FakeDownloadStateUseCase: PDownloadStateUseCase, @unchecked Sendable {
    var dataForId: [Int: Data] = [:]
    private(set) var requestedIds: [Int] = []

    func execute(id: Int) async throws -> Data {
        requestedIds.append(id)
        guard let data = dataForId[id] else { throw URLError(.fileDoesNotExist) }
        return data
    }
}

/// Neither is exercised by any scenario here: state pushing is not under
/// test. Trapping loudly on a call would fail the responsible test fast
/// rather than silently accepting an unplanned state upload.
private final class UnusedUploadStateUseCase: PUploadStateUseCase, @unchecked Sendable {
    func execute(romId: Int, emulator: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> StateSchema {
        fatalError("not used in these tests")
    }
}

private final class UnusedUpdateStateUseCase: PUpdateStateUseCase, @unchecked Sendable {
    func execute(id: Int, emulator: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> StateSchema {
        fatalError("not used in these tests")
    }
}

/// Records how many slot pushes overlap, each one taking a moment.
private final class OverlapRecordingStateSync: PStateSyncCoordinator, @unchecked Sendable {
    private(set) var finishedSlots: [Int] = []
    private(set) var maxInFlight = 0
    private var inFlight = 0

    func syncStates(romId: Int, mode: StateSyncCoordinator.Mode, emulator: String?) async -> [StateSyncCoordinator.SlotOutcome] { [] }

    func syncSlot(romId: Int, slot: Int, emulator: String?) async -> StateSyncCoordinator.SlotOutcome {
        inFlight += 1
        maxInFlight = max(maxInFlight, inFlight)
        try? await Task.sleep(for: .milliseconds(50))
        inFlight -= 1
        finishedSlots.append(slot)
        return .skipped
    }

    func statusSummary(romId: Int) async -> StateSyncCoordinator.StateSyncStatus { .inSync }
}

/// A state sync coordinator that always reports the same fixed outcome.
private final class FixedOutcomeStateSync: PStateSyncCoordinator, @unchecked Sendable {
    let outcome: StateSyncCoordinator.SlotOutcome
    init(outcome: StateSyncCoordinator.SlotOutcome) { self.outcome = outcome }

    func syncStates(romId: Int, mode: StateSyncCoordinator.Mode, emulator: String?) async -> [StateSyncCoordinator.SlotOutcome] { [] }
    func syncSlot(romId: Int, slot: Int, emulator: String?) async -> StateSyncCoordinator.SlotOutcome { outcome }
    func statusSummary(romId: Int) async -> StateSyncCoordinator.StateSyncStatus { .inSync }
}

/// What RomM 5.5 answers for a state a sync channel holds.
private final class ChannelHeldUpdateStateUseCase: PUpdateStateUseCase, @unchecked Sendable {
    func execute(id: Int, emulator: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> StateSchema {
        throw APIClientError.conflict("belongs to a sync channel")
    }
}

// MARK: - Tests

@MainActor
struct CloudSaveSyncServiceTests {

    private func makeStore() -> LocalSaveStoreRepository {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("CloudSaveSyncServiceTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        return LocalSaveStoreRepository(rootDirectory: tmp)
    }

    private func makeConfig(
        romId: Int = 1, emulator: String = "delta-ios", batteryFileName: String = "battery.sav",
        platformSlug: String? = nil
    ) -> CloudSaveSyncService.Config {
        .init(romId: romId, emulator: emulator, batteryFileName: batteryFileName, platformSlug: platformSlug)
    }

    private struct Fakes {
        let listSaves = FakeListServerSavesUseCase()
        let uploadSave = FakeUploadSaveUseCase()
        let updateSave = FakeUpdateSaveUseCase()
        let downloadSave = FakeDownloadSaveUseCase()
        let confirmDownload = FakeConfirmSaveDownloadUseCase()
        let listStates = FakeListServerStatesUseCase()
        let downloadState = FakeDownloadStateUseCase()
        let recordSync = FakeRecordSyncUseCase()
        let recordRun = FakeRecordSaveSyncRunUseCase()
        let syncDevice = FakeSyncDeviceRepository()
    }

    private func makeService(
        store: PSaveStore,
        fakes: Fakes,
        config: CloudSaveSyncService.Config,
        settings: FakeCloudSaveSyncSettings = FakeCloudSaveSyncSettings(),
        apiClient: PRommAPIClient = NegotiateFailingAPIClient(),
        updateState: PUpdateStateUseCase = UnusedUpdateStateUseCase(),
        stateSync: PStateSyncCoordinator? = nil,
        serverData: PServerDataScope = SingleServerDataScope()
    ) -> CloudSaveSyncService {
        CloudSaveSyncService(
            config: config,
            saveStore: store,
            listSavesUseCase: fakes.listSaves,
            uploadSaveUseCase: fakes.uploadSave,
            updateSaveUseCase: fakes.updateSave,
            downloadSaveUseCase: fakes.downloadSave,
            confirmSaveDownloadUseCase: fakes.confirmDownload,
            listStatesUseCase: fakes.listStates,
            uploadStateUseCase: UnusedUploadStateUseCase(),
            updateStateUseCase: updateState,
            downloadStateUseCase: fakes.downloadState,
            stateSyncCoordinator: stateSync,
            settings: settings,
            recordSyncUseCase: fakes.recordSync,
            recordRunUseCase: fakes.recordRun,
            apiClient: apiClient,
            syncDevice: fakes.syncDevice,
            serverData: serverData
        )
    }

    /// The save of a game whose server is not known must not reach whatever
    /// game this server has under the same id (#227).
    @Test func aGameThatIsNotAssignedIsNeitherPulledNorPushed() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0x01]))
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        fakes.listSaves.savesByRomId[1] = [
            FakeListServerSavesUseCase.makeSchema(id: 5, romId: 1, fileName: "battery.sav", updatedAt: .distantFuture)
        ]
        fakes.downloadSave.dataForId[5] = Data([0x02])
        let service = makeService(
            store: store, fakes: fakes, config: makeConfig(), serverData: HeldServerData(heldRomId: 1)
        )

        await service.pullBeforeLaunch()
        service.pushBattery(data: Data([0x03]))
        try await Task.sleep(for: .milliseconds(50))

        #expect(try store.readBattery(romId: 1) == Data([0x01]))
        #expect(fakes.uploadSave.calls.isEmpty)
    }

    /// Played on this device while the server was gone (#185): only the player
    /// may say which save wins.
    @Test func anUndecidedBatteryIsNeitherPulledNorPushed() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0x01]))
        try store.setBatteryModifiedAt(romId: 1, date: .distantPast)
        try store.setBatteryUndecided(romId: 1, true)
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        fakes.downloadSave.dataForId[5] = Data([0x02])
        let client = NegotiateStubAPIClient(responses: [SyncAction.download, .upload].map { action in
            makeNegotiateResponse(operations: [negotiateOperationJSON(
                action: action, romId: 1, fileName: "battery.sav", saveId: 5, slot: SaveSlot.battery, serverUpdatedAt: Date()
            )])
        })
        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client)

        await service.pullBeforeLaunch()
        await service.pushBatteryAsync(data: Data([0x01]))

        #expect(try store.readBattery(romId: 1) == Data([0x01]))
        #expect(fakes.uploadSave.calls.isEmpty)
        #expect(fakes.updateSave.calls.isEmpty)
        #expect(store.isBatteryUndecided(romId: 1))
    }

    // MARK: - Which saves the server is known to hold (#216)

    private func negotiated(_ action: SyncAction, serverHash: String? = nil) -> NegotiateStubAPIClient {
        var operation = negotiateOperationJSON(
            action: action, romId: 1, fileName: "battery.sav", saveId: 5, slot: SaveSlot.battery
        )
        operation["server_content_hash"] = serverHash
        return NegotiateStubAPIClient(response: makeNegotiateResponse(operations: [operation]))
    }

    @Test func aPullThatLeavesTheUploadOpenDoesNotConfirmTheSave() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0x01, 0x02]))
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"

        await makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: negotiated(.upload)).pullBeforeLaunch()

        #expect(!store.isBatteryOnServer(romId: 1))
    }

    @Test func aPullConfirmsASaveTheServerHasByteForByte() async throws {
        let store = makeStore()
        let data = Data([0x01, 0x02])
        try store.writeBattery(romId: 1, data: data)
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"

        let client = negotiated(.noOp, serverHash: SaveContentHash.of(data))
        await makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client).pullBeforeLaunch()

        #expect(store.isBatteryOnServer(romId: 1))
    }

    @Test func onlyASuccessfulPushConfirmsTheSave() async throws {
        let store = makeStore()
        let data = Data([0x01, 0x02])
        try store.writeBattery(romId: 1, data: data)
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let service = makeService(store: store, fakes: fakes, config: makeConfig())

        fakes.uploadSave.error = URLError(.notConnectedToInternet)
        await service.pushBatteryAsync(data: data)
        #expect(!store.isBatteryOnServer(romId: 1))

        fakes.uploadSave.error = nil
        await service.pushBatteryAsync(data: data)
        #expect(store.isBatteryOnServer(romId: 1))

        try store.writeBattery(romId: 1, data: Data([0x03]))
        #expect(!store.isBatteryOnServer(romId: 1))
    }

    /// Without a connection a push waits for its timeout, long enough to sign
    /// in to another server, where the same id is a different game (#227).
    @Test(arguments: [true, false])
    func aPushStillWaitingNeverReachesTheNextServer(isNegotiated: Bool) async throws {
        let device = try TestDevice()
        device.signIn(to: "https://home.example")
        let client = NegotiateStubAPIClient(calls: [{
            device.signIn(to: "https://friend.example")
            guard isNegotiated else { throw URLError(.timedOut) }
            return makeNegotiateResponse(operations: [
                negotiateOperationJSON(action: .upload, romId: 1, fileName: "battery.sav", slot: SaveSlot.battery)
            ])
        }])
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "home-device"
        let (scope, store) = device.syncAccess()
        let service = makeService(
            store: store, fakes: fakes, config: makeConfig(), apiClient: client, serverData: scope
        )

        await service.pushBatteryAsync(data: Data([0x01]))

        #expect(fakes.uploadSave.calls.isEmpty)
    }

    /// Two slots saved seconds apart must not build on the same snapshot,
    /// or the second push comes back as a branch.
    @Test func statePushesRunOneAfterAnother() async throws {
        let stateSync = OverlapRecordingStateSync()
        let service = makeService(store: makeStore(), fakes: Fakes(), config: makeConfig(), stateSync: stateSync)

        service.pushState(slot: 0)
        service.pushState(slot: 1)
        for _ in 0..<100 where stateSync.finishedSlots.count < 2 {
            try await Task.sleep(for: .milliseconds(20))
        }

        #expect(stateSync.finishedSlots == [0, 1])
        #expect(stateSync.maxInFlight == 1)
    }

    // MARK: - Pull battery + download confirmation

    /// After a downloaded battery save is written locally, the server is told
    /// this device now has it, so the next negotiate stops replanning the
    /// same download.
    @Test func downloadedBatterySaveConfirmsToServer() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.listSaves.savesByRomId[1] = [
            FakeListServerSavesUseCase.makeSchema(id: 42, romId: 1, fileName: "battery.sav", updatedAt: serverTime)
        ]
        fakes.downloadSave.dataForId[42] = Data([0x01, 0x02])

        let service = makeService(store: store, fakes: fakes, config: makeConfig())
        await service.pullBeforeLaunch()

        #expect(try store.readBattery(romId: 1) == Data([0x01, 0x02]))
        #expect(fakes.confirmDownload.calls.count == 1)
        #expect(fakes.confirmDownload.calls.first?.id == 42)
        #expect(fakes.confirmDownload.calls.first?.deviceId == "device-1")
    }

    /// Same guard as the negotiated path, for the pull without a plan: a blank
    /// server save must never overwrite a real local battery.
    @Test func pullBatteryDoesNotOverwriteANonBlankLocalWithABlankServerSave() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0x01, 0x02, 0x03]))
        try store.setBatteryModifiedAt(romId: 1, date: Date(timeIntervalSince1970: 1_000))

        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.listSaves.savesByRomId[1] = [
            FakeListServerSavesUseCase.makeSchema(id: 42, romId: 1, fileName: "battery.sav", updatedAt: serverTime)
        ]
        fakes.downloadSave.dataForId[42] = Data(repeating: 0x00, count: 0x2000)

        let service = makeService(store: store, fakes: fakes, config: makeConfig())
        await service.pullBeforeLaunch()

        #expect(try store.readBattery(romId: 1) == Data([0x01, 0x02, 0x03]))
        #expect(!store.isBatteryUndecided(romId: 1))
    }

    /// The confirmation is best effort: a failure there must not undo the
    /// download that already succeeded and was already written to disk.
    @Test func failedConfirmationStillLeavesTheDownloadedSaveInPlace() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.listSaves.savesByRomId[1] = [
            FakeListServerSavesUseCase.makeSchema(id: 42, romId: 1, fileName: "battery.sav", updatedAt: serverTime)
        ]
        fakes.downloadSave.dataForId[42] = Data([0x01, 0x02])
        fakes.confirmDownload.error = URLError(.notConnectedToInternet)

        let service = makeService(store: store, fakes: fakes, config: makeConfig())
        await service.pullBeforeLaunch()

        #expect(try store.readBattery(romId: 1) == Data([0x01, 0x02]))
        #expect(fakes.confirmDownload.calls.count == 1)
    }

    // MARK: - Pull states (basic case)

    @Test func pullStatesDownloadsANewerServerState() async throws {
        let store = makeStore()
        let fakes = Fakes()
        // No registered device at all: negotiate is skipped outright and the
        // legacy pull takes over for both battery (no-op, no server save) and
        // states.
        fakes.syncDevice.deviceIdToReturn = nil
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.listStates.statesByRomId[1] = [
            FakeListServerStatesUseCase.makeSchema(id: 30, romId: 1, fileName: "slot0.state", updatedAt: serverTime)
        ]
        fakes.downloadState.dataForId[30] = Data([0x10, 0x20])

        let service = makeService(store: store, fakes: fakes, config: makeConfig())
        await service.pullBeforeLaunch()

        #expect(try store.readState(romId: 1, slot: 0) == Data([0x10, 0x20]))
        #expect(fakes.downloadState.requestedIds == [30])
    }

    // MARK: - Unreachable server

    /// Offline or with the server down, the launch must not wait on the
    /// pull (issue #178), so nothing is fetched or recorded as synced.
    @Test func pullIsSkippedWhenTheServerIsNotReachable() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        fakes.listSaves.savesByRomId[1] = [
            FakeListServerSavesUseCase.makeSchema(id: 42, romId: 1, fileName: "battery.sav", updatedAt: Date())
        ]
        let apiClient = NegotiateFailingAPIClient()
        apiClient.isReachable = false

        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: apiClient)
        await service.pullBeforeLaunch()

        #expect(fakes.listSaves.requestedRomIds.isEmpty)
        #expect(fakes.downloadSave.calls.isEmpty)
        #expect(fakes.recordSync.calls.isEmpty)
    }

    // MARK: - Pull states, baseline-driven regression coverage

    /// The real bug report, on the pre-launch pull path: a state saved
    /// locally after the last sync, whose push never reached the server,
    /// must not be overwritten by a pull just because the server row was
    /// touched elsewhere and its `updated_at` moved on with no content
    /// change. The pull only ever downloads, so here that means leaving the
    /// local file alone entirely.
    @Test func pullStatesNeverOverwritesANeverPushedLocalSaveWhenTheServerRowIsOnlyTouched() async throws {
        let store = makeStore()
        let oldContent = Data([0x01])
        let baselineTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: baselineTime, contentHash: SaveContentHash.of(oldContent)
        ))
        try store.writeState(romId: 1, slot: 0, data: Data([0xAA]))
        try store.setStateModifiedAt(romId: 1, slot: 0, date: baselineTime.addingTimeInterval(60))
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = nil
        fakes.listStates.statesByRomId[1] = [
            FakeListServerStatesUseCase.makeSchema(id: 30, romId: 1, fileName: "slot0.state", updatedAt: baselineTime.addingTimeInterval(3_600))
        ]
        fakes.downloadState.dataForId[30] = oldContent

        let service = makeService(store: store, fakes: fakes, config: makeConfig())
        await service.pullBeforeLaunch()

        #expect(try store.readState(romId: 1, slot: 0) == Data([0xAA]))
    }

    /// A genuinely newer server state (another device's real save) is still
    /// pulled down, and the slot it overwrites stays recoverable via undo.
    @Test func pullStatesDownloadsAGenuinelyNewerServerStateAndBacksUpForUndo() async throws {
        let store = makeStore()
        let oldContent = Data([0xAA])
        let baselineTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.writeState(romId: 1, slot: 0, data: oldContent)
        try store.setStateModifiedAt(romId: 1, slot: 0, date: baselineTime)
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: baselineTime, contentHash: SaveContentHash.of(oldContent)
        ))
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = nil
        let newContent = Data([0xBB])
        fakes.listStates.statesByRomId[1] = [
            FakeListServerStatesUseCase.makeSchema(id: 30, romId: 1, fileName: "slot0.state", updatedAt: baselineTime.addingTimeInterval(3_600))
        ]
        fakes.downloadState.dataForId[30] = newContent

        let service = makeService(store: store, fakes: fakes, config: makeConfig())
        await service.pullBeforeLaunch()

        #expect(try store.readState(romId: 1, slot: 0) == newContent)
        #expect(store.hasUndoSave(romId: 1, slot: 0))
    }

    /// Migration case on the pull path: no baseline exists yet, but local
    /// and server already agree on the bytes. Nothing gets written, only the
    /// baseline is recorded.
    @Test func pullStatesRecordsBaselineWithoutOverwritingWhenMigratingWithIdenticalContent() async throws {
        let store = makeStore()
        let content = Data([0xAA])
        try store.writeState(romId: 1, slot: 0, data: content)
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = nil
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.listStates.statesByRomId[1] = [
            FakeListServerStatesUseCase.makeSchema(id: 30, romId: 1, fileName: "slot0.state", updatedAt: serverTime)
        ]
        fakes.downloadState.dataForId[30] = content

        let service = makeService(store: store, fakes: fakes, config: makeConfig())
        await service.pullBeforeLaunch()

        #expect(try store.readState(romId: 1, slot: 0) == content)
        let baseline = try store.readStateBaseline(romId: 1, slot: 0)
        #expect(baseline?.serverId == 30)
        #expect(baseline?.contentHash == SaveContentHash.of(content))
    }

    // MARK: - Push battery

    /// Every push carries this device's id, the fixed `battery` slot, and
    /// `autocleanup=true`; the server dedups and prunes now, not the client.
    @Test func pushSendsSlotDeviceIdAndAutocleanup() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-9"

        let service = makeService(store: store, fakes: fakes, config: makeConfig())
        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.uploadSave.calls.count == 1)
        #expect(fakes.uploadSave.calls.first?.slot == SaveSlot.battery)
        #expect(fakes.uploadSave.calls.first?.deviceId == "device-9")
        #expect(fakes.uploadSave.calls.first?.autocleanup == true)
        // Nothing here established that this device wins, so the server's
        // conflict guard has to stay on: no `overwrite` at all.
        #expect(fakes.uploadSave.calls.first?.overwrite == nil)
    }

    /// HTTP 409 means the slot moved on the server since this device's last
    /// sync. It must be caught, not surfaced as a hard failure.
    @Test func pushConflictIsCaughtNotThrown() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        fakes.uploadSave.error = APIClientError.conflict("slot moved")

        let service = makeService(store: store, fakes: fakes, config: makeConfig())
        // Reaching this point without the `await` throwing already proves the
        // conflict was caught internally, not just its usual side effects.
        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.recordSync.calls.isEmpty)
        #expect(fakes.recordRun.outcomes.map(\.conflicts) == [1])
    }

    // MARK: - Push battery, RomM 5.5 sync channels

    /// RomM 5.5 freezes a row a sync channel holds and answers its PUT with
    /// 409. The push then adds a new version, still guarded, no overwrite.
    @Test func pushUploadsANewVersionWhenTheRowIsHeldBySyncChannel() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let (service, _) = await makeServiceAfterPull(id: 42, fakes: fakes, store: store)
        fakes.updateSave.error = APIClientError.conflict("belongs to a sync channel")

        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.updateSave.calls.map(\.id) == [42])
        #expect(fakes.uploadSave.calls.count == 1)
        #expect(fakes.uploadSave.calls.first?.slot == SaveSlot.battery)
        #expect(fakes.uploadSave.calls.first?.deviceId == "device-1")
        #expect(fakes.uploadSave.calls.first?.overwrite == nil)
        #expect(fakes.recordRun.outcomes.map(\.uploaded) == [1])
        #expect(fakes.recordRun.outcomes.map(\.failed) == [0])
    }

    /// The negotiated push reaches the same fallback when it names a held row.
    @Test func negotiatedPushUploadsANewVersionWhenTheRowIsHeldBySyncChannel() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        fakes.updateSave.error = APIClientError.conflict("belongs to a sync channel")
        let client = NegotiateStubAPIClient(response: makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .upload, romId: 1, fileName: "battery.sav", saveId: 77)
        ]))

        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client)
        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.updateSave.calls.map(\.id) == [77])
        #expect(fakes.uploadSave.calls.count == 1)
        #expect(fakes.uploadSave.calls.first?.overwrite == nil)
    }

    /// A failed push shows in the sync status, the next good one clears it.
    @Test func aSuccessfulPushReplacesAFailedOneInTheSyncStatus() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let (service, _) = await makeServiceAfterPull(id: 42, fakes: fakes, store: store)
        fakes.updateSave.error = APIClientError.invalidResponse(500, "boom")
        await service.pushBatteryAsync(data: Data([0xAA]))
        fakes.updateSave.error = nil

        await service.pushBatteryAsync(data: Data([0xBB]))

        #expect(fakes.recordRun.outcomes.map(\.failed) == [1, 0])
        #expect(SaveSyncStatus(run: try #require(fakes.recordRun.outcomes.last)) == .synced(at: fakes.recordRun.outcomes.last?.date))
    }

    /// A conflict negotiate reports up front shows the same way as a 409.
    @Test func aNegotiatedConflictShowsInTheSyncStatus() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let client = NegotiateStubAPIClient(response: makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .conflict, romId: 1, fileName: "battery.sav", saveId: 77)
        ]))

        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client)
        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.recordRun.outcomes.map(\.conflicts) == [1])
    }

    /// The new version becomes the row the next push targets.
    @Test func pushTargetsTheNewVersionAfterTheFallback() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let (service, _) = await makeServiceAfterPull(id: 42, fakes: fakes, store: store)
        fakes.updateSave.error = APIClientError.conflict("belongs to a sync channel")
        await service.pushBatteryAsync(data: Data([0xAA]))
        #expect(fakes.uploadSave.calls.count == 1)
        let newId = 501
        fakes.listSaves.savesByRomId[1] = [
            FakeListServerSavesUseCase.makeSchema(id: newId, romId: 1, fileName: "battery.sav", updatedAt: .distantPast)
        ]
        fakes.downloadSave.dataForId[newId] = Data([0xAA])
        fakes.updateSave.error = nil

        await service.pushBatteryAsync(data: Data([0xBB]))

        #expect(fakes.updateSave.calls.map(\.id) == [42, newId])
    }

    /// When the new version is refused too, the slot really moved on: that
    /// stays a conflict and shows up in the sync status.
    @Test func pushReportsAConflictWhenTheNewVersionIsRefusedToo() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let (service, _) = await makeServiceAfterPull(id: 42, fakes: fakes, store: store)
        fakes.updateSave.error = APIClientError.conflict("belongs to a sync channel")
        fakes.uploadSave.error = APIClientError.conflict("slot has a newer save")

        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.recordRun.outcomes.map(\.conflicts) == [1])
        #expect(fakes.recordRun.outcomes.map(\.failed) == [0])
    }

    /// A state push the server refuses for a sync channel must not fail
    /// silently: the sync status says why.
    @Test func statePushHeldBySyncChannelShowsInTheSyncStatus() async throws {
        let store = makeStore()
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: serverTime, contentHash: SaveContentHash.of(Data([0x01]))
        ))
        try store.writeState(romId: 1, slot: 0, data: Data([0x02]))
        let fakes = Fakes()
        fakes.listStates.statesByRomId[1] = [
            FakeListServerStatesUseCase.makeSchema(id: 30, romId: 1, fileName: "slot0.state", updatedAt: serverTime)
        ]
        let service = makeService(
            store: store, fakes: fakes, config: makeConfig(), updateState: ChannelHeldUpdateStateUseCase()
        )

        await service.pushStateAsync(slot: 0)

        #expect(fakes.recordRun.outcomes.map(\.failureReason) == [StateSyncCoordinator.heldBySyncChannelReason])
        #expect(SaveSyncStatus(run: try #require(fakes.recordRun.outcomes.first))
            == .failed(reason: StateSyncCoordinator.heldBySyncChannelReason))
    }

    /// A snapshot kept as a branch is not a failure to fix, but the sync
    /// status still has to say the channel moved on.
    @Test func statePushKeptAsBranchShowsInTheSyncStatus() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let stateSync = FixedOutcomeStateSync(outcome: .keptAsBranch)
        let service = makeService(store: store, fakes: fakes, config: makeConfig(), stateSync: stateSync)

        await service.pushStateAsync(slot: 0)

        #expect(fakes.recordRun.outcomes.map(\.failureReason) == [StateSyncCoordinator.keptAsBranchReason])
    }

    /// Any other error on the update is not a channel hold, so no new version.
    @Test func pushDoesNotFallBackOnOtherErrors() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let (service, _) = await makeServiceAfterPull(id: 42, fakes: fakes, store: store)
        fakes.updateSave.error = APIClientError.invalidResponse(500, "boom")

        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.uploadSave.calls.isEmpty)
        #expect(fakes.recordRun.outcomes.map(\.failed) == [1])
    }

    /// Replacing a row in place has no conflict guard of its own, so a push
    /// may only do it while the server row is still the one this session
    /// pulled.
    @Test func pushUpdatesInPlaceWhileTheServerRowIsUnchanged() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let (service, _) = await makeServiceAfterPull(id: 42, fakes: fakes, store: store)

        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.updateSave.calls.count == 1)
        #expect(fakes.updateSave.calls.first?.id == 42)
        #expect(fakes.uploadSave.calls.isEmpty)
    }

    /// A play session can run for hours. If another device wrote that row in
    /// the meantime, the push has to leave it alone instead of silently
    /// replacing a save this device never saw.
    @Test func pushLeavesTheRowAloneWhenAnotherDeviceWroteIt() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let (service, pulledAt) = await makeServiceAfterPull(id: 42, fakes: fakes, store: store)
        fakes.listSaves.savesByRomId[1] = [
            FakeListServerSavesUseCase.makeSchema(
                id: 42, romId: 1, fileName: "battery.sav", updatedAt: pulledAt.addingTimeInterval(60)
            )
        ]
        fakes.downloadSave.dataForId[42] = Data([0x09])

        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.updateSave.calls.isEmpty)
        #expect(fakes.uploadSave.calls.isEmpty)
    }

    /// The row can also be gone, deleted or pruned by autocleanup. Then there
    /// is nothing to replace and a fresh, guarded upload is the right move.
    @Test func pushUploadsAFreshRowWhenTheKnownOneIsGone() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let (service, _) = await makeServiceAfterPull(id: 42, fakes: fakes, store: store)
        fakes.listSaves.savesByRomId[1] = []

        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.updateSave.calls.isEmpty)
        #expect(fakes.uploadSave.calls.count == 1)
        #expect(fakes.uploadSave.calls.first?.overwrite == nil)
    }

    /// Unverifiable is treated like moved: without an answer from the server
    /// there is no way to tell a safe replace from a clobber.
    @Test func pushLeavesTheRowAloneWhenTheServerCannotBeChecked() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let (service, _) = await makeServiceAfterPull(id: 42, fakes: fakes, store: store)
        fakes.listSaves.error = APIClientError.invalidResponse(500, "offline")

        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.updateSave.calls.isEmpty)
        #expect(fakes.uploadSave.calls.isEmpty)
    }

    /// A service in the state a launch leaves it in: it knows the server's
    /// battery row and when that row was last written. The timestamp comes
    /// back with it, so a test can move the row forward from it.
    private func makeServiceAfterPull(
        id: Int, fakes: Fakes, store: PSaveStore
    ) async -> (service: CloudSaveSyncService, pulledAt: Date) {
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        fakes.syncDevice.deviceIdToReturn = "device-1"
        fakes.listSaves.savesByRomId[1] = [
            FakeListServerSavesUseCase.makeSchema(id: id, romId: 1, fileName: "battery.sav", updatedAt: serverTime)
        ]
        fakes.downloadSave.dataForId[id] = Data([0x01])

        let service = makeService(store: store, fakes: fakes, config: makeConfig())
        await service.pullBeforeLaunch()
        return (service, serverTime)
    }

    /// `pushBattery` is the fire-and-forget entry point production code
    /// calls; disabled sync must still short-circuit before any work starts.
    @Test func pushBatteryDoesNothingWhenSyncIsDisabled() async throws {
        let store = makeStore()
        let fakes = Fakes()
        let settings = FakeCloudSaveSyncSettings(isEnabled: false)
        let service = makeService(store: store, fakes: fakes, config: makeConfig(), settings: settings)

        service.pushBattery(data: Data([0xAA]))

        #expect(fakes.uploadSave.calls.isEmpty)
    }

    // MARK: - Which row a negotiated push updates

    /// Negotiate is scoped to this ROM: without `rom_ids` the server would plan
    /// the whole library on every launch, so the request must name the ROM
    /// being synced.
    @Test func negotiateRequestIsScopedToTheCurrentRom() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let response = makeNegotiateResponse(operations: [])
        let client = NegotiateStubAPIClient(response: response)

        let service = makeService(store: store, fakes: fakes, config: makeConfig(romId: 7), apiClient: client)
        await service.pullBeforeLaunch()

        #expect(client.requestedRomIds == [[7]])
    }

    /// There is no unique constraint on (rom_id, slot) server-side, so
    /// negotiate can return more than one non-state row for this ROM. The
    /// row whose name matches this device's own battery file name must win,
    /// no matter where it sits in the response, so the next push updates
    /// that row instead of a stray one belonging to a different save.
    ///
    /// Without the deterministic pick this fails: the old "last one wins"
    /// loop instead learns "other.sav" (id 200), the last matching entry in
    /// the response, and `pushBatteryAsync` would update the wrong row.
    @Test func pushPrefersTheRowMatchingThisDevicesFileNameOverTheLastOne() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        fakes.listSaves.savesByRomId[1] = [
            FakeListServerSavesUseCase.makeSchema(id: 100, romId: 1, fileName: "battery.sav"),
            FakeListServerSavesUseCase.makeSchema(id: 200, romId: 1, fileName: "other.sav")
        ]
        let pullResponse = makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .noOp, romId: 1, fileName: "battery.sav", saveId: 100),
            negotiateOperationJSON(action: .noOp, romId: 1, fileName: "other.sav", saveId: 200)
        ])
        // The push negotiates again with its own current bytes; the same two
        // candidates come back, now as upload verdicts, so the pick must
        // still land on the row matching this device's own file name.
        let pushResponse = makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .upload, romId: 1, fileName: "battery.sav", saveId: 100),
            negotiateOperationJSON(action: .upload, romId: 1, fileName: "other.sav", saveId: 200)
        ])
        let client = NegotiateStubAPIClient(calls: [{ pullResponse }, { pushResponse }])

        let service = makeService(store: store, fakes: fakes, config: makeConfig(batteryFileName: "battery.sav"), apiClient: client)
        await service.pullBeforeLaunch()

        await service.pushBatteryAsync(data: Data([0xBB]))
        #expect(fakes.updateSave.calls.count == 1)
        #expect(fakes.updateSave.calls.first?.id == 100)
    }

    /// When none of the candidates' names match this device's own file name,
    /// the pick still has to be deterministic: the first candidate, not
    /// whichever the response happens to list last.
    @Test func pushPicksTheFirstCandidateWhenNoneMatchesTheFileName() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        fakes.listSaves.savesByRomId[1] = [
            FakeListServerSavesUseCase.makeSchema(id: 100, romId: 1, fileName: "a.sav"),
            FakeListServerSavesUseCase.makeSchema(id: 200, romId: 1, fileName: "b.sav")
        ]
        let pullResponse = makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .noOp, romId: 1, fileName: "a.sav", saveId: 100),
            negotiateOperationJSON(action: .noOp, romId: 1, fileName: "b.sav", saveId: 200)
        ])
        let pushResponse = makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .upload, romId: 1, fileName: "a.sav", saveId: 100),
            negotiateOperationJSON(action: .upload, romId: 1, fileName: "b.sav", saveId: 200)
        ])
        let client = NegotiateStubAPIClient(calls: [{ pullResponse }, { pushResponse }])

        let service = makeService(store: store, fakes: fakes, config: makeConfig(batteryFileName: "battery.sav"), apiClient: client)
        await service.pullBeforeLaunch()

        await service.pushBatteryAsync(data: Data([0xBB]))
        #expect(fakes.updateSave.calls.count == 1)
        #expect(fakes.updateSave.calls.first?.id == 100)
    }

    /// A row with a slot set to something other than the battery slot is not
    /// a battery row at all and must not be learned as one, even though its
    /// file name does not end in ".state". A `nil` slot (old server rows)
    /// still counts, since the server sends `null` for pre-existing battery
    /// saves.
    @Test func pushIgnoresARowWithADifferentSlot() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let pullResponse = makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .noOp, romId: 1, fileName: "slotted.sav", saveId: 999, slot: "3")
        ])
        // Push negotiates its own battery entry, which has no counterpart on
        // the server yet, so it comes back as a fresh upload.
        let pushResponse = makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .upload, romId: 1, fileName: "battery.sav")
        ])
        let client = NegotiateStubAPIClient(calls: [{ pullResponse }, { pushResponse }])

        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client)
        await service.pullBeforeLaunch()

        await service.pushBatteryAsync(data: Data([0xBB]))
        #expect(fakes.uploadSave.calls.count == 1)
        #expect(fakes.updateSave.calls.isEmpty)
    }

    // MARK: - Push via negotiate

    /// A `no_op` verdict means the server already has this exact content, so
    /// the push must not upload or update anything.
    @Test func pushSkipsWhenNegotiateReportsNoOp() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let response = makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .noOp, romId: 1, fileName: "battery.sav", saveId: 77)
        ])
        let client = NegotiateStubAPIClient(response: response)

        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client)
        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.uploadSave.calls.isEmpty)
        #expect(fakes.updateSave.calls.isEmpty)
    }

    /// An `upload` verdict that names an existing row must update it in
    /// place (PUT), not create a second row for the same slot.
    @Test func pushUpdatesInPlaceWhenNegotiateReportsUploadWithASaveId() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let response = makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .upload, romId: 1, fileName: "battery.sav", saveId: 77)
        ])
        let client = NegotiateStubAPIClient(response: response)

        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client)
        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.updateSave.calls.count == 1)
        #expect(fakes.updateSave.calls.first?.id == 77)
        #expect(fakes.updateSave.calls.first?.deviceId == "device-1")
        #expect(fakes.uploadSave.calls.isEmpty)
    }

    /// An `upload` verdict without a save id means the server has no row for
    /// this slot yet, so the push must create one (POST) instead of updating.
    @Test func pushCreatesAFreshRowWhenNegotiateReportsUploadWithoutASaveId() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let response = makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .upload, romId: 1, fileName: "battery.sav")
        ])
        let client = NegotiateStubAPIClient(response: response)

        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client)
        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.uploadSave.calls.count == 1)
        #expect(fakes.uploadSave.calls.first?.slot == SaveSlot.battery)
        #expect(fakes.uploadSave.calls.first?.deviceId == "device-1")
        #expect(fakes.updateSave.calls.isEmpty)
    }

    /// A `conflict` verdict means both sides changed since they last agreed,
    /// so the push must leave the row alone rather than guess a winner.
    @Test func pushLeavesTheRowAloneWhenNegotiateReportsAConflict() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let response = makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .conflict, romId: 1, fileName: "battery.sav", saveId: 77)
        ])
        let client = NegotiateStubAPIClient(response: response)

        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client)
        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.updateSave.calls.isEmpty)
        #expect(fakes.uploadSave.calls.isEmpty)
    }

    // MARK: - Conflicts when a game starts

    private static let bothChanged = "Both sides changed since last sync"

    /// A conflict over save 5 in the battery slot.
    private func conflict(
        _ reason: String?, updatedAt: Date = Date(timeIntervalSinceNow: 3_600), others: [[String: Any]] = []
    ) -> SyncNegotiateResponse {
        var operation = negotiateOperationJSON(
            action: .conflict, romId: 1, fileName: "web.srm", saveId: 5, slot: SaveSlot.battery,
            serverUpdatedAt: updatedAt
        )
        operation["reason"] = reason
        return makeNegotiateResponse(operations: [operation] + others)
    }

    private struct ConflictSetup {
        let store: LocalSaveStoreRepository
        let fakes: Fakes
        let service: CloudSaveSyncService
        func backups() throws -> [Data] {
            try store.listBatteryBackups(romId: 1).map { try store.readBatteryBackup(romId: 1, fileName: $0.fileName) }
        }
    }

    private func setUpConflict(isSynced: Bool, server: Data = Data([0x02]), responses: [SyncNegotiateResponse]) throws -> ConflictSetup {
        let store = makeStore(), fakes = Fakes(), local = Data([0x01])
        try store.writeBattery(romId: 1, data: local)
        if isSynced { try store.confirmBattery(romId: 1, contentHash: SaveContentHash.of(local)) }
        fakes.syncDevice.deviceIdToReturn = "device-1"
        fakes.downloadSave.dataForId = [5: server, 6: Data([0x06])]
        let client = NegotiateStubAPIClient(responses: responses)
        return ConflictSetup(store: store, fakes: fakes, service: makeService(
            store: store, fakes: fakes, config: makeConfig(), apiClient: client
        ))
    }

    /// Played here, uploaded, played on in the web player: nothing is lost by
    /// taking the server's save, and new progress goes up again.
    @Test func aConflictOverASyncedSaveTakesTheServersAndSyncsOn() async throws {
        let upload = makeNegotiateResponse(operations: [negotiateOperationJSON(
            action: .upload, romId: 1, fileName: "web.srm", saveId: 5, slot: SaveSlot.battery
        )])
        let game = try setUpConflict(isSynced: true, responses: [conflict(Self.bothChanged), upload])

        await game.service.pullBeforeLaunch()

        #expect(try game.store.readBattery(romId: 1) == Data([0x02]))
        #expect(try game.backups() == [Data([0x01])])
        #expect(!game.store.isBatteryUndecided(romId: 1))
        #expect(game.store.batteryChosenAt(romId: 1) != nil)
        #expect(game.fakes.confirmDownload.calls.map(\.id) == [5])

        await game.service.pushBatteryAsync(data: Data([0x03]))
        #expect(game.fakes.updateSave.calls.map(\.fileData) == [Data([0x03])])
    }

    @Test(arguments: [
        (false, "Both sides changed since last sync"),
        (true, "The client's version was kept as a branch"),
        (true, "Something a newer server says"),
        (true, nil)
    ] as [(Bool, String?)])
    func anyOtherConflictIsLeftToThePlayer(isSynced: Bool, reason: String?) async throws {
        let upload = makeNegotiateResponse(operations: [negotiateOperationJSON(
            action: .upload, romId: 1, fileName: "web.srm", saveId: 5, slot: SaveSlot.battery
        )])
        let game = try setUpConflict(isSynced: isSynced, responses: [conflict(reason), upload])

        await game.service.pullBeforeLaunch()
        await game.service.pushBatteryAsync(data: Data([0x01]))

        #expect(try game.store.readBattery(romId: 1) == Data([0x01]))
        #expect(game.store.isBatteryUndecided(romId: 1))
        #expect(game.fakes.updateSave.calls.isEmpty && game.fakes.uploadSave.calls.isEmpty)
        #expect(game.fakes.recordRun.outcomes.last?.conflicts == 1)
        #expect(game.fakes.recordSync.calls.isEmpty, "a game with an open conflict is not synced")
    }

    /// A newer save in another slot used to replace the local one by date.
    @Test func aNewerSaveInAnotherSlotDoesNotHideTheConflict() async throws {
        let autosave = negotiateOperationJSON(
            action: .download, romId: 1, fileName: "auto.srm", saveId: 6, slot: "autosave",
            serverUpdatedAt: Date(timeIntervalSinceNow: 7_200)
        )
        let unsynced = try setUpConflict(isSynced: false, responses: [conflict(Self.bothChanged, others: [autosave])])
        await unsynced.service.pullBeforeLaunch()
        #expect(try unsynced.store.readBattery(romId: 1) == Data([0x01]))
        #expect(unsynced.store.isBatteryUndecided(romId: 1))

        let synced = try setUpConflict(isSynced: true, responses: [conflict(Self.bothChanged, others: [autosave])])
        await synced.service.pullBeforeLaunch()
        #expect(try synced.store.readBattery(romId: 1) == Data([0x06]))
    }

    /// Played here with sync off, then in the web player: RomM sees two slots
    /// and plans an upload and a download instead of a conflict.
    @Test(arguments: [true, false])
    func aNewerSaveInAnotherSlotNeverReplacesAnUnsyncedOne(isSynced: Bool) async throws {
        let plan = makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .upload, romId: 1, fileName: "web.srm", slot: SaveSlot.battery),
            negotiateOperationJSON(
                action: .download, romId: 1, fileName: "auto.srm", saveId: 6, slot: "autosave",
                serverUpdatedAt: Date(timeIntervalSinceNow: 3_600)
            )
        ])
        let game = try setUpConflict(isSynced: isSynced, responses: [plan, plan])

        await game.service.pullBeforeLaunch()

        #expect(try game.store.readBattery(romId: 1) == Data([isSynced ? 0x06 : 0x01]))
        #expect(game.store.isBatteryUndecided(romId: 1) == !isSynced)
    }

    /// The save here can stem from another slot than the one in conflict.
    @Test func anOlderServerSaveIsNeverTakenUnasked() async throws {
        let older = Date(timeIntervalSinceNow: -3_600)
        let game = try setUpConflict(isSynced: true, responses: [conflict(Self.bothChanged, updatedAt: older)])

        await game.service.pullBeforeLaunch()

        #expect(try game.store.readBattery(romId: 1) == Data([0x01]))
        #expect(game.store.isBatteryUndecided(romId: 1))
    }

    @Test func aBlankServerSaveNeverSettlesAConflict() async throws {
        let game = try setUpConflict(
            isSynced: true, server: Data(repeating: 0xFF, count: 16), responses: [conflict(Self.bothChanged)]
        )

        await game.service.pullBeforeLaunch()

        #expect(try game.store.readBattery(romId: 1) == Data([0x01]))
        #expect(try game.backups().isEmpty)
    }

    /// The server's save changed while the game ran: the next start asks.
    @Test func aConflictAfterPlayingIsAskedAboutNextTime() async throws {
        let game = try setUpConflict(isSynced: false, responses: [conflict(Self.bothChanged)])

        await game.service.pushBatteryAsync(data: Data([0x01]))

        #expect(game.store.isBatteryUndecided(romId: 1))
        #expect(game.fakes.recordRun.outcomes.last?.conflicts == 1)
    }

    /// Whatever a pull replaces can be brought back.
    @Test func aPullSetsTheSaveItReplacesAside() async throws {
        let game = try setUpConflict(isSynced: true, responses: [makeNegotiateResponse(operations: [negotiateOperationJSON(
            action: .download, romId: 1, fileName: "web.srm", saveId: 5, slot: SaveSlot.battery,
            serverUpdatedAt: Date(timeIntervalSinceNow: 3_600)
        )])])

        await game.service.pullBeforeLaunch()

        #expect(try game.store.readBattery(romId: 1) == Data([0x02]))
        #expect(try game.backups() == [Data([0x01])])
    }

    // MARK: - Servers without a sync plan (RomM before 4.9.0)

    private static let hourAgo = Date(timeIntervalSinceNow: -3_600)
    private static let inAnHour = Date(timeIntervalSinceNow: 3_600)

    /// Save 5 on a server that knows neither devices nor `negotiate`.
    private func setUpOldServer(
        local: Data?, confirmed: Data?, server: Data?, serverUpdatedAt: Date = Self.inAnHour
    ) throws -> ConflictSetup {
        let store = makeStore(), fakes = Fakes()
        if let local { try store.writeBattery(romId: 1, data: local) }
        if let confirmed { try store.confirmBattery(romId: 1, contentHash: SaveContentHash.of(confirmed)) }
        fakes.listSaves.savesByRomId[1] = [
            FakeListServerSavesUseCase.makeSchema(id: 5, romId: 1, fileName: "web.srm", updatedAt: serverUpdatedAt)
        ]
        if let server { fakes.downloadSave.dataForId[5] = server }
        return ConflictSetup(store: store, fakes: fakes, service: makeService(store: store, fakes: fakes, config: makeConfig()))
    }

    private static let mine = Data([0x01]), theirs = Data([0x02]), older = Data([0x03])

    /// Played here without uploading it, the server has something else.
    @Test(arguments: [nil, older], [hourAgo, inAnHour])
    func withoutAPlanDifferentSavesAreLeftToThePlayer(confirmed: Data?, serverUpdatedAt: Date) async throws {
        let game = try setUpOldServer(local: Self.mine, confirmed: confirmed, server: Self.theirs, serverUpdatedAt: serverUpdatedAt)

        await game.service.pullBeforeLaunch()
        await game.service.pushBatteryAsync(data: Self.mine)

        #expect(try game.store.readBattery(romId: 1) == Self.mine)
        #expect(game.store.isBatteryUndecided(romId: 1))
        #expect(game.fakes.updateSave.calls.isEmpty && game.fakes.uploadSave.calls.isEmpty)
        #expect(game.fakes.recordRun.outcomes.last?.conflicts == 1)
    }

    /// The local save is on the server already, so nothing is lost.
    @Test func withoutAPlanANewerServerSaveReplacesASyncedOneAndSyncsOn() async throws {
        let game = try setUpOldServer(local: Self.mine, confirmed: Self.mine, server: Self.theirs)

        await game.service.pullBeforeLaunch()

        #expect(try game.store.readBattery(romId: 1) == Self.theirs)
        #expect(try game.backups() == [Self.mine])
        #expect(!game.store.isBatteryUndecided(romId: 1))

        await game.service.pushBatteryAsync(data: Data([0x04]))
        #expect(game.fakes.updateSave.calls.map(\.fileData) == [Data([0x04])])
        #expect(game.fakes.updateSave.calls.map(\.fileName) == ["web.srm"], "RomM 4.7 writes to whatever name it is given")
    }

    @Test func withoutAPlanTheSaveIsTakenWhenThereIsNoneHere() async throws {
        let game = try setUpOldServer(local: nil, confirmed: nil, server: Self.theirs)

        await game.service.pullBeforeLaunch()

        #expect(try game.store.readBattery(romId: 1) == Self.theirs)
        #expect(!game.store.isBatteryUndecided(romId: 1))
    }

    @Test func withoutAPlanEqualSavesAreConfirmedInsteadOfAskedAbout() async throws {
        let game = try setUpOldServer(local: Self.mine, confirmed: nil, server: Self.mine)

        await game.service.pullBeforeLaunch()

        #expect(game.store.isBatteryOnServer(romId: 1))
        #expect(!game.store.isBatteryUndecided(romId: 1))
        #expect(game.fakes.updateSave.calls.isEmpty)
    }

    /// Only this device moved on since the last sync.
    @Test func withoutAPlanProgressMadeHereGoesUp() async throws {
        let game = try setUpOldServer(local: Self.mine, confirmed: Self.older, server: Self.older, serverUpdatedAt: Self.hourAgo)

        await game.service.pullBeforeLaunch()
        await game.service.pushBatteryAsync(data: Self.mine)

        #expect(game.fakes.updateSave.calls.map(\.fileData) == [Self.mine])
        #expect(!game.store.isBatteryUndecided(romId: 1))
    }

    @Test func withoutAPlanProgressNeverGoesIntoAnotherSlot() async throws {
        let game = try setUpOldServer(local: Self.mine, confirmed: Self.older, server: Self.older)
        game.fakes.listSaves.savesByRomId[1]?[0].slot = "autosave"

        await game.service.pushBatteryAsync(data: Self.mine)

        #expect(game.fakes.updateSave.calls.isEmpty)
        #expect(game.fakes.uploadSave.calls.map(\.fileData) == [Self.mine])
    }

    /// Played offline: the start pulled nothing, so only the push can notice.
    @Test func withoutAPlanAPushNeverReplacesASaveItHasNotSeen() async throws {
        let game = try setUpOldServer(local: Self.mine, confirmed: nil, server: Self.theirs)

        await game.service.pushBatteryAsync(data: Self.mine)

        #expect(game.fakes.updateSave.calls.isEmpty && game.fakes.uploadSave.calls.isEmpty)
        #expect(game.store.isBatteryUndecided(romId: 1))
    }

    /// Not knowing what is up there is no permission to replace it.
    @Test func withoutAPlanAnUnreadableServerSaveIsLeftAlone() async throws {
        let game = try setUpOldServer(local: Self.mine, confirmed: nil, server: nil)

        await game.service.pullBeforeLaunch()
        await game.service.pushBatteryAsync(data: Self.mine)

        #expect(try game.store.readBattery(romId: 1) == Self.mine)
        #expect(game.fakes.updateSave.calls.isEmpty && game.fakes.uploadSave.calls.isEmpty)
        #expect(!game.store.isBatteryUndecided(romId: 1))
    }

    /// A failed negotiate must not silently drop the save.
    @Test func pushUploadsAFreshRowWhenNegotiateFailsAndTheServerHasNone() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-9"
        let client = NegotiateFailingAPIClient()

        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client)
        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(fakes.uploadSave.calls.count == 1)
        #expect(fakes.uploadSave.calls.first?.deviceId == "device-9")
    }

    /// The push's negotiate request must stay scoped to this ROM and must
    /// not drag in any other save/state, or a single battery write at exit
    /// would get planned against the whole library.
    @Test func pushNegotiateRequestNamesOnlyTheRomAndTheBatteryFile() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let response = makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .noOp, romId: 7, fileName: "battery.sav", saveId: 77)
        ])
        let client = NegotiateStubAPIClient(response: response)

        let service = makeService(store: store, fakes: fakes, config: makeConfig(romId: 7), apiClient: client)
        await service.pushBatteryAsync(data: Data([0xAA]))

        #expect(client.requestedRomIds == [[7]])
        #expect(client.requests.first?.saves.count == 1)
        #expect(client.requests.first?.saves.first?.slot == SaveSlot.battery)
    }

    // MARK: - applyDownload widens to any slot

    /// A `download` operation for a row parked under a different slot (e.g. a
    /// web upload landing under `slot=autosave`) is still a valid download
    /// candidate for this ROM's battery (issue #208): when it is genuinely
    /// newer than the non-blank local battery, it is applied. A later
    /// push still creates this device's own row.
    @Test func applyDownloadAppliesAGenuinelyNewerRowFromAForeignSlotButNeverUpdatesIt() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0xAA]))
        try store.confirmBattery(romId: 1, contentHash: SaveContentHash.of(Data([0xAA])))
        let oldLocalTime = Date(timeIntervalSince1970: 1_600_000_000)
        try store.setBatteryModifiedAt(romId: 1, date: oldLocalTime)
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let newerServerTime = oldLocalTime.addingTimeInterval(3600)
        let pullResponse = makeNegotiateResponse(operations: [
            negotiateOperationJSON(
                action: .download, romId: 1, fileName: "other-device.sav", saveId: 999, slot: "autosave",
                serverUpdatedAt: newerServerTime
            )
        ])
        // Push negotiates its own battery entry separately; it has no
        // counterpart on the server yet (the foreign-slot row is a different
        // save), so it comes back as a fresh upload.
        let pushResponse = makeNegotiateResponse(operations: [
            negotiateOperationJSON(action: .upload, romId: 1, fileName: "battery.sav")
        ])
        let client = NegotiateStubAPIClient(calls: [{ pullResponse }, { pushResponse }])
        // Not all-0xFF/all-0x00, so this counts as a real save, not a blank
        // candidate that Fix 1's blank-guard would have to reject.
        fakes.downloadSave.dataForId[999] = Data([0x12, 0x34])

        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client)
        await service.pullBeforeLaunch()

        #expect(fakes.downloadSave.calls.map(\.id) == [999])
        #expect(try store.readBattery(romId: 1) == Data([0x12, 0x34]))
        #expect(fakes.confirmDownload.calls.map(\.id) == [999])

        await service.pushBatteryAsync(data: Data([0xBB]))
        #expect(fakes.uploadSave.calls.count == 1)
        #expect(fakes.updateSave.calls.isEmpty)
    }

    /// A download candidate under a foreign slot that is newer than local
    /// still must not apply when the local battery is not blank and is itself
    /// newer, since nothing says this device's own save lost.
    @Test func applyDownloadSkipsAForeignSlotRowOlderThanANonBlankLocalBattery() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0xAA]))
        let localTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.setBatteryModifiedAt(romId: 1, date: localTime)
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let olderServerTime = localTime.addingTimeInterval(-3600)
        let pullResponse = makeNegotiateResponse(operations: [
            negotiateOperationJSON(
                action: .download, romId: 1, fileName: "autosave.sav", saveId: 999, slot: "autosave",
                serverUpdatedAt: olderServerTime
            )
        ])
        let client = NegotiateStubAPIClient(response: pullResponse)

        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client)
        await service.pullBeforeLaunch()

        #expect(fakes.downloadSave.calls.isEmpty)
        #expect(try store.readBattery(romId: 1) == Data([0xAA]))
    }

    /// A missing/blank local battery never blocks a download from any
    /// non-null slot, which is exactly the web-upload scenario in issue #208:
    /// the save lands under `slot=autosave` and must still be pulled down
    /// even though this device never had a real battery of its own yet.
    @Test func applyDownloadAppliesAnAutosaveRowWhenNoLocalBatteryExists() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        let pullResponse = makeNegotiateResponse(operations: [
            negotiateOperationJSON(
                action: .download, romId: 1, fileName: "autosave.sav", saveId: 999, slot: "autosave",
                serverUpdatedAt: serverTime
            )
        ])
        let client = NegotiateStubAPIClient(response: pullResponse)
        fakes.downloadSave.dataForId[999] = Data([0xFF])

        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client)
        await service.pullBeforeLaunch()

        #expect(fakes.downloadSave.calls.map(\.id) == [999])
        #expect(try store.readBattery(romId: 1) == Data([0xFF]))
    }

    /// A GBA battery downloaded with mGBA's 16-byte RTC footer must have it
    /// trimmed before being written, or the core silently treats it as empty
    /// (the core only accepts an exact size; see `GBABatteryFooter`).
    @Test func applyDownloadTrimsTheRTCFooterOffTheWrittenBattery() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        let pullResponse = makeNegotiateResponse(operations: [
            negotiateOperationJSON(
                action: .download, romId: 1, fileName: "autosave.sav", saveId: 999, slot: "autosave",
                serverUpdatedAt: serverTime
            )
        ])
        let client = NegotiateStubAPIClient(response: pullResponse)
        fakes.downloadSave.dataForId[999] = Data(repeating: 0x5A, count: 0x20000 + 16)

        let service = makeService(store: store, fakes: fakes, config: makeConfig(platformSlug: "gba"), apiClient: client)
        await service.pullBeforeLaunch()

        #expect(try store.readBattery(romId: 1)?.count == 0x20000)
    }

    /// Only applies for the GBA platform: an untagged (or non-GBA) config
    /// must never trim, since another platform's own save can collide with a
    /// GBA size plus the footer (see `GBABatteryFooter`).
    @Test func applyDownloadDoesNotTrimWhenThePlatformIsNotGBA() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        let pullResponse = makeNegotiateResponse(operations: [
            negotiateOperationJSON(
                action: .download, romId: 1, fileName: "autosave.sav", saveId: 999, slot: "autosave",
                serverUpdatedAt: serverTime
            )
        ])
        let client = NegotiateStubAPIClient(response: pullResponse)
        fakes.downloadSave.dataForId[999] = Data(repeating: 0x5A, count: 0x2000 + 16)

        let service = makeService(store: store, fakes: fakes, config: makeConfig(platformSlug: "snes"), apiClient: client)
        await service.pullBeforeLaunch()

        #expect(try store.readBattery(romId: 1)?.count == 0x2000 + 16)
    }

    /// A blank candidate from a foreign slot must never overwrite a real
    /// local save, but the download still has to be confirmed or the server
    /// keeps replanning it (issue #209 follow-up).
    @Test func applyDownloadDoesNotOverwriteANonBlankLocalBatteryWithABlankCandidate() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0x01, 0x02, 0x03]))
        try store.confirmBattery(romId: 1, contentHash: SaveContentHash.of(Data([0x01, 0x02, 0x03])))
        try store.setBatteryModifiedAt(romId: 1, date: Date(timeIntervalSince1970: 1_000))

        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        let pullResponse = makeNegotiateResponse(operations: [
            negotiateOperationJSON(
                action: .download, romId: 1, fileName: "autosave.sav", saveId: 999, slot: "autosave",
                serverUpdatedAt: serverTime
            )
        ])
        let client = NegotiateStubAPIClient(response: pullResponse)
        fakes.downloadSave.dataForId[999] = Data(repeating: 0xFF, count: 0x2000)

        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client)
        await service.pullBeforeLaunch()

        #expect(try store.readBattery(romId: 1) == Data([0x01, 0x02, 0x03]))
        #expect(fakes.confirmDownload.calls.map(\.id) == [999])
    }

    // MARK: - pushBatteryAsync never uploads a blank battery

    /// A never-written battery (all 0xFF) must never go up, or it would
    /// overwrite a real server save with nothing (issue #208).
    @Test func pushSkipsABlankBattery() async throws {
        let store = makeStore()
        let fakes = Fakes()
        fakes.syncDevice.deviceIdToReturn = "device-1"
        let client = NegotiateStubAPIClient(response: makeNegotiateResponse(operations: []))

        let service = makeService(store: store, fakes: fakes, config: makeConfig(), apiClient: client)
        await service.pushBatteryAsync(data: Data(repeating: 0xFF, count: 0x8000))

        #expect(client.requests.isEmpty)
        #expect(fakes.uploadSave.calls.isEmpty)
        #expect(fakes.updateSave.calls.isEmpty)
    }
}
