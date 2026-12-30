import Testing
import Foundation
@testable import romm

/// Answers negotiation with a canned plan and records what was reported.
private final class FakeNegotiateClient: StubRommAPIClient, @unchecked Sendable {
    var operations: [SyncOperationSchema] = []
    var errorToThrow: Error?
    /// Thrown by the first call only, so a test can script a failure the use
    /// case is meant to recover from.
    var errorOnFirstCall: Error?
    /// Nil reproduces a server too old to open a sync session at all.
    var sessionIdToReturn: Int? = 1
    private(set) var reportedSaves: [ClientSaveState] = []
    private(set) var reportedDeviceId: String?
    private(set) var reportedRomIds: [Int]?
    private(set) var negotiateCount = 0
    var whileNegotiating: (() -> Void)?

    override func negotiateSync(_ body: SyncNegotiateRequest) async throws -> SyncNegotiateResponse {
        negotiateCount += 1
        whileNegotiating?()
        if let errorToThrow { throw errorToThrow }
        if let first = errorOnFirstCall {
            errorOnFirstCall = nil
            throw first
        }
        reportedSaves = body.saves
        reportedDeviceId = body.deviceId
        reportedRomIds = body.romIds
        return Self.response(operations, sessionId: sessionIdToReturn)
    }

    /// Builds a response through the decoder, since the schemas only have
    /// decoding initialisers.
    private static func response(_ operations: [SyncOperationSchema], sessionId: Int?) -> SyncNegotiateResponse {
        var payload: [String: Any] = [
            "operations": operations.map(Self.operationJSON),
            "total_upload": operations.filter { $0.action == .upload }.count,
            "total_download": operations.filter { $0.action == .download }.count,
            "total_conflict": operations.filter { $0.action == .conflict }.count,
            "total_no_op": operations.filter { $0.action == .noOp }.count
        ]
        if let sessionId { payload["session_id"] = sessionId }
        let data = try! JSONSerialization.data(withJSONObject: payload)
        return try! JSONDecoder().decode(SyncNegotiateResponse.self, from: data)
    }

    private static func operationJSON(_ op: SyncOperationSchema) -> [String: Any] {
        var json: [String: Any] = ["action": op.action.rawValue]
        if let romId = op.romId { json["rom_id"] = romId }
        if let saveId = op.saveId { json["save_id"] = saveId }
        if let fileName = op.fileName { json["file_name"] = fileName }
        if let slot = op.slot { json["slot"] = slot }
        if let reason = op.reason { json["reason"] = reason }
        if let serverContentHash = op.serverContentHash { json["server_content_hash"] = serverContentHash }
        if let serverUpdatedAt = op.serverUpdatedAt {
            json["server_updated_at"] = ISO8601DateFormatter().string(from: serverUpdatedAt)
        }
        return json
    }
}

private final class FakeSyncDevice: PSyncDeviceRepository, @unchecked Sendable {
    var availability: SyncAPIAvailability = .available
    var idToReturn: String? = "device-1"
    /// Handed out after `forgetDevice()`, so a test can script a re-registration.
    var idAfterForgetting: String?
    private(set) var forgetCount = 0
    var snapshotSyncAvailableToReturn = false
    func syncAPIAvailability() async -> SyncAPIAvailability { availability }
    func snapshotSyncAvailable() async -> Bool { snapshotSyncAvailableToReturn }
    func deviceId() async -> String? { idToReturn }
    func forgetDevice() {
        forgetCount += 1
        if let idAfterForgetting { idToReturn = idAfterForgetting }
    }
    func completeSyncSession(sessionId: String, operationsCompleted: Int, operationsFailed: Int) async throws {}
}

struct SyncPreviewUseCaseTests {

    private func makeStore() -> LocalSaveStoreRepository {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("SyncPreviewUseCaseTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        return LocalSaveStoreRepository(rootDirectory: tmp)
    }

    private func makeUseCase(
        store: PSaveStore,
        client: FakeNegotiateClient = FakeNegotiateClient(),
        device: FakeSyncDevice = FakeSyncDevice(),
        token: FakeTokenProvider = FakeTokenProvider(),
        serverData: PServerDataScope = SingleServerDataScope()
    ) -> SyncPreviewUseCase {
        SyncPreviewUseCase(
            saveStore: store, syncDevice: device, apiClient: client, tokenProvider: token, serverData: serverData
        )
    }

    private func operation(
        _ action: SyncAction,
        romId: Int? = 1,
        fileName: String? = "battery.sav",
        slot: String? = SaveSlot.battery,
        reason: String? = nil,
        saveId: Int? = nil,
        serverContentHash: String? = nil,
        serverUpdatedAt: Date? = nil
    ) -> SyncOperationSchema {
        var json: [String: Any] = ["action": action.rawValue]
        if let romId { json["rom_id"] = romId }
        if let fileName { json["file_name"] = fileName }
        if let slot { json["slot"] = slot }
        if let reason { json["reason"] = reason }
        if let saveId { json["save_id"] = saveId }
        if let serverContentHash { json["server_content_hash"] = serverContentHash }
        if let serverUpdatedAt { json["server_updated_at"] = ISO8601DateFormatter().string(from: serverUpdatedAt) }
        let data = try! JSONSerialization.data(withJSONObject: json)
        return try! JSONDecoder().decode(SyncOperationSchema.self, from: data)
    }

    /// RomM only plans a download here, but the save on this device never went up.
    @Test(arguments: [
        ("Save exists on client but not on server", SyncAction.upload, SyncPreviewOperation.Direction.conflict),
        ("The channel moved on from the client's version", .download, .download),
        ("Client holds a version removed on the server", .download, .download),
        ("Server save is newer (no sync history)", .download, .conflict)
    ])
    func aNewerServerSaveOnlyReplacesOneTheServerHad(
        reason: String, action: SyncAction, expected: SyncPreviewOperation.Direction
    ) async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([1]))
        let client = FakeNegotiateClient()
        client.operations = [
            operation(action, reason: reason, saveId: 4, serverUpdatedAt: Date(timeIntervalSinceNow: 1_800)),
            operation(.download, slot: "autosave", saveId: 5, serverUpdatedAt: Date(timeIntervalSinceNow: 3_600))
        ]

        let preview = try await makeUseCase(store: store, client: client).execute(romIds: [1])

        #expect(preview.operations.map(\.direction) == [expected])
        #expect(preview.operations.map(\.saveId) == [5])
    }

    /// "Sync Now" follows the same rule as a game start.
    @Test(arguments: [true, false])
    func aConflictOverASyncedSaveIsADownload(isSynced: Bool) async throws {
        let store = makeStore(), local = Data([1])
        try store.writeBattery(romId: 1, data: local)
        if isSynced { try store.confirmBattery(romId: 1, contentHash: SaveContentHash.of(local)) }
        let client = FakeNegotiateClient()
        client.operations = [
            operation(.conflict, reason: "Both sides changed since last sync", saveId: 4,
                      serverUpdatedAt: Date(timeIntervalSince1970: 100)),
            operation(.download, fileName: "auto.srm", slot: "autosave", saveId: 5, serverUpdatedAt: .distantFuture)
        ]

        let preview = try await makeUseCase(store: store, client: client).execute(romIds: [1])

        #expect(preview.operations.map(\.direction) == [isSynced ? .download : .conflict])
        #expect(preview.operations.map(\.replacesSyncedSave) == [isSynced])
        #expect(preview.operations.map(\.saveId) == [5])
    }

    @Test(arguments: [SyncAction.upload, .download, .noOp, .conflict])
    func anUndecidedBatteryIsAConflictWhateverTheServerPlans(action: SyncAction) async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([1]))
        try store.setBatteryUndecided(romId: 1, true)
        let client = FakeNegotiateClient()
        client.operations = [
            operation(action, saveId: 4, serverUpdatedAt: Date(timeIntervalSince1970: 100)),
            operation(.download, fileName: "web.sav", slot: "autosave", saveId: 5, serverUpdatedAt: Date(timeIntervalSince1970: 200))
        ]

        let preview = try await makeUseCase(store: store, client: client).execute(romIds: [1])

        #expect(preview.operations.map(\.direction) == [.conflict])
        #expect(preview.conflicts.first?.saveId == 5)
    }

    @Test func anUndecidedBatteryTheServerDoesNotKnowIsStillAsked() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([1]))
        try store.setBatteryUndecided(romId: 1, true)
        let client = FakeNegotiateClient()
        client.operations = [operation(.upload)]

        let preview = try await makeUseCase(store: store, client: client).execute(romIds: [1])

        #expect(preview.conflicts.count == 1)
        #expect(preview.conflicts.first?.saveId == nil)
    }

    @Test func anIdenticalServerCopySettlesAnUndecidedBattery() async throws {
        let store = makeStore()
        let data = Data([1])
        try store.writeBattery(romId: 1, data: data)
        try store.setBatteryUndecided(romId: 1, true)
        let client = FakeNegotiateClient()
        client.operations = [operation(.noOp, saveId: 4, serverContentHash: SaveContentHash.of(data))]

        #expect(try await makeUseCase(store: store, client: client).execute(romIds: [1]).isUpToDate)
        #expect(!store.isBatteryUndecided(romId: 1))
    }

    // MARK: - Which saves the server is known to hold (#216)

    @Test func onlyAnIdenticalServerCopyConfirmsASave() async throws {
        let store = makeStore()
        let data = Data([1, 2])
        for romId in [1, 2, 3] { try store.writeBattery(romId: romId, data: data) }
        let client = FakeNegotiateClient()
        client.operations = [
            operation(.noOp, romId: 1, serverContentHash: SaveContentHash.of(data)),
            operation(.noOp, romId: 2, serverContentHash: SaveContentHash.of(Data([9]))),
            operation(.upload, romId: 3)
        ]

        _ = try await makeUseCase(store: store, client: client).execute(romIds: nil)

        #expect([1, 2, 3].map(store.isBatteryOnServer) == [true, false, false])
    }

    @MainActor @Test func aPlanThatArrivesAfterASwitchConfirmsNothingForTheNextServer() async throws {
        let device = try TestDevice()
        let data = Data([1, 2])
        device.signIn(to: "https://friend.example")
        try device.saves.writeBattery(romId: 1, data: data)
        device.signIn(to: "https://home.example")

        let client = FakeNegotiateClient()
        client.operations = [operation(.noOp, serverContentHash: SaveContentHash.of(data))]
        client.whileNegotiating = { device.signIn(to: "https://friend.example") }
        _ = try await makeUseCase(store: device.saves, client: client, serverData: device.serverData)
            .execute(romIds: nil)

        #expect(!device.saves.isBatteryOnServer(romId: 1))
    }

    // MARK: - Saves without a server (#227)

    @Test func savesThatAreNotAssignedAreNeitherReportedNorPlanned() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 7, data: Data([1]))
        try store.writeBattery(romId: 8, data: Data([2]))
        let client = FakeNegotiateClient()
        client.operations = [operation(.upload, romId: 7), operation(.upload, romId: 8)]

        let preview = try await makeUseCase(
            store: store, client: client, serverData: HeldServerData(heldRomId: 7)
        ).execute(romIds: nil)

        #expect(client.reportedSaves.map(\.romId) == [8])
        #expect(preview.operations.map(\.romId) == [8])
    }

    @Test func aSingleGameThatIsNotAssignedSaysSo() async throws {
        let client = FakeNegotiateClient()
        await #expect(throws: SyncPreviewError.notAssigned) {
            try await makeUseCase(
                store: makeStore(), client: client, serverData: HeldServerData(heldRomId: 7)
            ).execute(romIds: [7])
        }
        #expect(client.negotiateCount == 0)
    }

    // MARK: - What gets reported

    /// The slot is the whole point: the server never pairs a save that arrives
    /// without one, so a preview that omitted it would report every save as
    /// absent and plan an upload for all of them.
    @Test func reportsBatterySavesUnderTheBatterySlot() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 7, data: Data([0xCA, 0xFE]))
        let client = FakeNegotiateClient()

        _ = try await makeUseCase(store: store, client: client).execute(romIds: nil)

        #expect(client.reportedSaves.count == 1)
        #expect(client.reportedSaves.first?.slot == SaveSlot.battery)
        #expect(client.reportedSaves.first?.romId == 7)
        #expect(client.reportedDeviceId == "device-1")
    }

    /// An empty battery file is not a save; reporting it would have the server
    /// plan an upload of nothing over a real save.
    @Test func skipsEmptyBatteryFiles() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 7, data: Data())
        let client = FakeNegotiateClient()

        _ = try await makeUseCase(store: store, client: client).execute(romIds: nil)

        #expect(client.reportedSaves.isEmpty)
    }

    // MARK: - What comes back

    @Test func mapsEveryDirection() async throws {
        let client = FakeNegotiateClient()
        client.operations = [
            operation(.upload, romId: 1),
            operation(.download, romId: 2),
            operation(.conflict, romId: 3)
        ]

        let preview = try await makeUseCase(store: makeStore(), client: client).execute(romIds: nil)

        #expect(preview.uploads.map(\.romId) == [1])
        #expect(preview.downloads.map(\.romId) == [2])
        #expect(preview.conflicts.map(\.romId) == [3])
        #expect(!preview.isUpToDate)
    }

    @Test func reportsAgreementWhenNothingWouldChange() async throws {
        let client = FakeNegotiateClient()
        client.operations = [operation(.noOp, romId: 1)]

        let preview = try await makeUseCase(store: makeStore(), client: client).execute(romIds: nil)

        #expect(preview.isUpToDate)
    }

    /// `.noOp` is the fourth known direction: mapped through, not dropped like
    /// `.unknown`, just excluded from `uploads`/`downloads`/`conflicts`.
    @Test func mapsNoOpAsItsOwnDirectionRatherThanDroppingIt() async throws {
        let client = FakeNegotiateClient()
        client.operations = [operation(.noOp, romId: 1)]

        let preview = try await makeUseCase(store: makeStore(), client: client).execute(romIds: nil)

        #expect(preview.operations.map(\.romId) == [1])
        #expect(preview.operations.first?.direction == .noOp)
    }

    /// This preview reports battery saves only, so an operation about a state
    /// came from somewhere else and would misstate what syncing here does.
    @Test func dropsSaveStateOperations() async throws {
        let client = FakeNegotiateClient()
        client.operations = [
            operation(.download, romId: 1, fileName: "slot0.state", slot: "0"),
            operation(.download, romId: 2, fileName: "battery.sav")
        ]

        let preview = try await makeUseCase(store: makeStore(), client: client).execute(romIds: nil)

        #expect(preview.downloads.map(\.romId) == [2])
    }

    /// The server plans per (rom_id, slot), so a ROM with rows under other
    /// slots (another client's autosave save, or one a web upload landed
    /// under) still comes back with an operation for each of them. A
    /// download is accepted from any such slot (issue #208): the one row a
    /// web-uploaded save shows up under is exactly how it ever gets synced.
    /// Only a null slot is dropped, since that is archival (pre-slot rows, or
    /// rows negotiate already excludes from pairing).
    @Test func acceptsDownloadsFromAnyNonNullSlotButDropsTheNullSlot() async throws {
        let client = FakeNegotiateClient()
        client.operations = [
            operation(.download, romId: 1, slot: "autosave"),
            operation(.download, romId: 2, slot: "default"),
            operation(.download, romId: 3, slot: SaveSlot.battery),
            operation(.download, romId: 4, slot: nil)
        ]

        let preview = try await makeUseCase(store: makeStore(), client: client).execute(romIds: nil)

        #expect(preview.downloads.map(\.romId).sorted() == [1, 2, 3])
    }

    /// When a ROM has more than one download candidate across slots (e.g. a
    /// web-uploaded autosave and this device's own battery row both planned),
    /// only the newest is ever shown, never both.
    @Test func picksOnlyTheNewestDownloadCandidateWhenARomHasSeveral() async throws {
        let client = FakeNegotiateClient()
        client.operations = [
            operation(.download, romId: 1, fileName: "autosave.sav", slot: "autosave", saveId: 50),
            operation(.download, romId: 1, fileName: "battery.sav", slot: SaveSlot.battery, saveId: 60)
        ]

        let preview = try await makeUseCase(store: makeStore(), client: client).execute(romIds: nil)

        #expect(preview.downloads.count == 1)
    }

    /// Negotiate keeps reporting a foreign-slot row as a download until that
    /// exact row is confirmed, including one older than the local battery that
    /// nothing would ever apply. Showing it anyway made such a game look
    /// permanently "pending download" (issue #208 follow-up).
    @Test func dropsAnOlderForeignSlotDownloadNextToANewerLocalBattery() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0xAA, 0xBB]))
        try store.setBatteryModifiedAt(romId: 1, date: Date())
        let client = FakeNegotiateClient()
        client.operations = [
            operation(.download, romId: 1, slot: "autosave", serverUpdatedAt: Date().addingTimeInterval(-3_600))
        ]

        let preview = try await makeUseCase(store: store, client: client).execute(romIds: nil)

        #expect(preview.downloads.isEmpty)
    }

    /// A foreign-slot row byte-identical to the local battery is never worth
    /// downloading, whatever its timestamp says.
    @Test func dropsAForeignSlotDownloadWithTheSameContentAsTheLocalBattery() async throws {
        let store = makeStore()
        let data = Data([0x11, 0x22, 0x33])
        try store.writeBattery(romId: 1, data: data)
        try store.setBatteryModifiedAt(romId: 1, date: Date().addingTimeInterval(-3_600))
        let client = FakeNegotiateClient()
        client.operations = [
            operation(
                .download, romId: 1, slot: "autosave",
                serverContentHash: SaveContentHash.of(data), serverUpdatedAt: Date()
            )
        ]

        let preview = try await makeUseCase(store: store, client: client).execute(romIds: nil)

        #expect(preview.downloads.isEmpty)
    }

    /// A blank local battery (or none at all) never blocks a download,
    /// regardless of how the timestamps compare.
    @Test func keepsTheDownloadWhenTheLocalBatteryIsBlank() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data(repeating: 0xFF, count: 8))
        try store.setBatteryModifiedAt(romId: 1, date: Date())
        let client = FakeNegotiateClient()
        client.operations = [
            operation(.download, romId: 1, slot: "autosave", serverUpdatedAt: Date().addingTimeInterval(-3_600))
        ]

        let preview = try await makeUseCase(store: store, client: client).execute(romIds: nil)

        #expect(preview.downloads.map(\.romId) == [1])
    }

    /// A qualifying download makes a same-ROM upload moot: the pre-launch pull
    /// would apply the download next, undoing any push done in the meantime.
    @Test func keepsOnlyTheDownloadWhenARomHasBothAQualifyingDownloadAndAnUpload() async throws {
        let store = makeStore()
        let client = FakeNegotiateClient()
        client.operations = [
            operation(.download, romId: 1, slot: "autosave", saveId: 50),
            operation(.upload, romId: 1, slot: SaveSlot.battery)
        ]

        let preview = try await makeUseCase(store: store, client: client).execute(romIds: nil)

        #expect(preview.downloads.map(\.romId) == [1])
        #expect(preview.uploads.isEmpty)
    }

    /// A newer server can plan something this build has no name for. Showing it
    /// as one of the four known directions would misdescribe a change the user
    /// is being asked to approve.
    @Test func dropsOperationsItCannotName() async throws {
        let client = FakeNegotiateClient()
        client.operations = [operation(.unknown, romId: 1), operation(.upload, romId: 2)]

        let preview = try await makeUseCase(store: makeStore(), client: client).execute(romIds: nil)

        #expect(preview.operations.map(\.romId) == [2])
    }

    @Test func dropsOperationsWithoutARom() async throws {
        let client = FakeNegotiateClient()
        client.operations = [operation(.upload, romId: nil)]

        let preview = try await makeUseCase(store: makeStore(), client: client).execute(romIds: nil)

        #expect(preview.operations.isEmpty)
    }

    /// The server's wording is kept rather than reworded, so a surprising plan
    /// can be traced back to what the server actually said.
    @Test func keepsTheServersReason() async throws {
        let client = FakeNegotiateClient()
        client.operations = [operation(.download, reason: "Server save is newer (no sync history)")]

        let preview = try await makeUseCase(store: makeStore(), client: client).execute(romIds: nil)

        #expect(preview.downloads.first?.reason == "Server save is newer (no sync history)")
    }

    // MARK: - States the screen has to explain

    @Test func failsWithoutAServer() async throws {
        let token = FakeTokenProvider()
        token.serverURL = nil

        await #expect(throws: SyncPreviewError.notConnected) {
            try await makeUseCase(store: makeStore(), token: token).execute(romIds: nil)
        }
    }

    @Test func failsOnAServerWithoutTheSyncAPI() async throws {
        let device = FakeSyncDevice()
        device.availability = .serverTooOld(version: "4.8.1")

        await #expect(throws: SyncPreviewError.serverTooOld(version: "4.8.1")) {
            try await makeUseCase(store: makeStore(), device: device).execute(romIds: nil)
        }
    }

    /// An unestablished version is its own case: reporting it as too old told
    /// users on a current server to upgrade it.
    @Test func separatesAnUnknownVersionFromAnOldOne() async throws {
        let device = FakeSyncDevice()
        device.availability = .unknown

        await #expect(throws: SyncPreviewError.serverVersionUnknown) {
            try await makeUseCase(store: makeStore(), device: device).execute(romIds: nil)
        }
    }

    @Test func failsWhenTheDeviceCannotRegister() async throws {
        let device = FakeSyncDevice()
        device.idToReturn = nil

        await #expect(throws: SyncPreviewError.deviceRegistrationFailed) {
            try await makeUseCase(store: makeStore(), device: device).execute(romIds: nil)
        }
    }

    @Test func surfacesANegotiationFailure() async throws {
        let client = FakeNegotiateClient()
        client.errorToThrow = URLError(.timedOut)

        await #expect(throws: SyncPreviewError.self) {
            try await makeUseCase(store: makeStore(), client: client).execute(romIds: nil)
        }
    }

    // MARK: - Fields the runner resolves downloads and sessions by

    /// New in this branch: the runner resolves a download by save id and can
    /// skip one whose content already matches (see `SaveSyncRunner`), both of
    /// which only work if negotiate's `save_id` and `server_content_hash`
    /// survive the mapping onto `SyncPreviewOperation`.
    @Test func mapsSaveIdAndContentHashOntoTheOperation() async throws {
        let client = FakeNegotiateClient()
        client.operations = [operation(.download, romId: 5, saveId: 77, serverContentHash: "abc123")]

        let preview = try await makeUseCase(store: makeStore(), client: client).execute(romIds: nil)

        #expect(preview.downloads.first?.saveId == 77)
        #expect(preview.downloads.first?.serverContentHash == "abc123")
    }

    @Test func mapsSessionIdOntoThePreview() async throws {
        let client = FakeNegotiateClient()
        client.sessionIdToReturn = 42

        let preview = try await makeUseCase(store: makeStore(), client: client).execute(romIds: nil)

        #expect(preview.sessionId == "42")
    }

    /// A server too old to open a sync session simply omits `session_id`; the
    /// preview must carry that absence through rather than inventing one.
    @Test func sessionIdIsNilWhenTheServerDoesNotOpenOne() async throws {
        let client = FakeNegotiateClient()
        client.sessionIdToReturn = nil

        let preview = try await makeUseCase(store: makeStore(), client: client).execute(romIds: nil)

        #expect(preview.sessionId == nil)
    }

    @Test func emptyOperationListProducesAValidEmptyPreview() async throws {
        let client = FakeNegotiateClient()
        client.operations = []

        let preview = try await makeUseCase(store: makeStore(), client: client).execute(romIds: nil)

        #expect(preview.operations.isEmpty)
        #expect(preview.uploads.isEmpty)
        #expect(preview.downloads.isEmpty)
        #expect(preview.conflicts.isEmpty)
        #expect(preview.isUpToDate)
    }

    @Test func reportedSaveCountMatchesTheNumberOfReportedSaves() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0x01]))
        try store.writeBattery(romId: 2, data: Data([0x02]))
        try store.writeBattery(romId: 3, data: Data()) // empty, not reported

        let preview = try await makeUseCase(store: store, client: FakeNegotiateClient()).execute(romIds: nil)

        #expect(preview.reportedSaveCount == 2)
    }

    // MARK: - collectBatterySaves edge cases

    /// When a store cannot say when a battery file last changed, the epoch is
    /// used rather than "now": that reads as the oldest possible save, so
    /// negotiate prefers the server's copy instead of assuming this one just
    /// changed.
    @Test func missingModificationDateFallsBackToTheEpoch() async throws {
        let store = FakeSaveStore()
        store.romIds = [7]
        store.batteryData[7] = Data([0xCA, 0xFE])
        let client = FakeNegotiateClient()

        _ = try await makeUseCase(store: store, client: client).execute(romIds: nil)

        #expect(client.reportedSaves.first?.updatedAt == Date(timeIntervalSince1970: 0))
    }

    // MARK: - A device the server no longer knows

    /// The device id is stored once and kept, so a server that lost its device
    /// row answers every later negotiate with a 404. Without registering again
    /// sync would stay broken for good, which is exactly the state the account
    /// badge would then report for ever.
    @Test func aDeviceTheServerForgotIsRegisteredAgainAndTheSyncGoesThrough() async throws {
        let store = makeStore()
        try store.writeBattery(romId: 1, data: Data([0x01]))
        let client = FakeNegotiateClient()
        client.errorOnFirstCall = APIClientError.invalidResponse(404, "Device with ID device-1 not found")
        let device = FakeSyncDevice()
        device.idAfterForgetting = "device-2"

        let preview = try await makeUseCase(store: store, client: client, device: device).execute(romIds: nil)

        #expect(device.forgetCount == 1)
        #expect(client.negotiateCount == 2)
        #expect(client.reportedDeviceId == "device-2")
        // The plan belongs to the device it was actually negotiated for, not
        // to the id the server had just rejected.
        #expect(preview.deviceId == "device-2")
    }

    /// Registering again is worth one attempt, not a loop. A server that keeps
    /// refusing has to surface as a failure.
    @Test func aSecondRefusalIsReportedRatherThanRetried() async throws {
        let store = makeStore()
        let client = FakeNegotiateClient()
        client.errorToThrow = APIClientError.invalidResponse(404, "Device with ID device-1 not found")
        let device = FakeSyncDevice()
        device.idAfterForgetting = "device-2"

        await #expect(throws: SyncPreviewError.self) {
            _ = try await makeUseCase(store: store, client: client, device: device).execute(romIds: nil)
        }
        #expect(client.negotiateCount == 2)
    }

    /// Nothing to register again with, so the device error is reported as it
    /// is rather than dressed up as a negotiation failure.
    @Test func aFailedReRegistrationIsReportedAsADeviceProblem() async throws {
        let store = makeStore()
        let client = FakeNegotiateClient()
        client.errorOnFirstCall = APIClientError.invalidResponse(404, "not found")
        let device = FakeSyncDevice()
        device.idAfterForgetting = nil

        await #expect(throws: SyncPreviewError.deviceRegistrationFailed) {
            _ = try await makeUseCase(store: store, client: client, device: device).execute(romIds: nil)
        }
    }

    // MARK: - Scoping

    @Test func aNilRomIdsReportsEveryBatterySaveAndSendsNoRomIdsFilter() async throws {
        let store = FakeSaveStore()
        store.romIds = [1, 2]
        store.batteryData = [1: Data([0x01]), 2: Data([0x02])]
        let client = FakeNegotiateClient()

        let preview = try await makeUseCase(store: store, client: client).execute(romIds: nil)

        #expect(preview.reportedSaveCount == 2)
        #expect(client.reportedSaves.map(\.romId).sorted() == [1, 2])
        #expect(client.reportedRomIds == nil)
    }

    @Test func scopedRomIdsLimitsReportedSavesAndForwardsTheFilter() async throws {
        let store = FakeSaveStore()
        store.romIds = [1, 2]
        store.batteryData = [1: Data([0x01]), 2: Data([0x02])]
        let client = FakeNegotiateClient()

        let preview = try await makeUseCase(store: store, client: client).execute(romIds: [2])

        #expect(preview.reportedSaveCount == 1)
        #expect(client.reportedSaves.map(\.romId) == [2])
        #expect(client.reportedRomIds == [2])
    }
}
