import Testing
import Foundation
@testable import romm

private final class ListStatesStub: PListServerStatesUseCase, @unchecked Sendable {
    var states: [StateSchema] = []
    var error: Error?

    func execute(romId: Int) async throws -> [StateSchema] {
        if let error { throw error }
        return states
    }
}

private final class UploadStateSpy: PUploadStateUseCase, @unchecked Sendable {
    private(set) var emulators: [String?] = []
    private(set) var fileNames: [String] = []
    var error: Error?

    func execute(romId: Int, emulator: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> StateSchema {
        emulators.append(emulator)
        fileNames.append(fileName)
        if let error { throw error }
        return makeState(id: 40, fileName: fileName, updatedAt: Date())
    }
}

private final class UpdateStateSpy: PUpdateStateUseCase, @unchecked Sendable {
    private(set) var emulators: [String?] = []
    var error: Error?

    func execute(id: Int, emulator: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> StateSchema {
        emulators.append(emulator)
        if let error { throw error }
        return makeState(id: id, fileName: fileName, updatedAt: Date())
    }
}

private final class DownloadStateStub: PDownloadStateUseCase, @unchecked Sendable {
    var data: Data?
    private(set) var callCount = 0

    func execute(id: Int) async throws -> Data {
        callCount += 1
        guard let data else { throw URLError(.fileDoesNotExist) }
        return data
    }
}

private func makeState(id: Int, fileName: String, updatedAt: Date, emulator: String? = nil) -> StateSchema {
    StateSchema(
        id: id, romId: 1, userId: 1, fileName: fileName, fileNameNoTags: fileName,
        fileNameNoExt: fileName, fileExtension: "state", filePath: "", fileSizeBytes: 0,
        fullPath: "", downloadPath: "", missingFromFs: false, createdAt: updatedAt,
        updatedAt: updatedAt, emulator: emulator, screenshot: nil
    )
}

struct StateSyncCoordinatorTests {
    private let listStates = ListStatesStub()
    private let uploadState = UploadStateSpy()
    private let updateState = UpdateStateSpy()
    private let downloadState = DownloadStateStub()
    private let store: LocalSaveStoreRepository = {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("StateSyncCoordinatorTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return LocalSaveStoreRepository(rootDirectory: dir)
    }()

    private func makeCoordinator() -> StateSyncCoordinator {
        StateSyncCoordinator(
            saveStore: store,
            listStatesUseCase: listStates,
            uploadStateUseCase: uploadState,
            updateStateUseCase: updateState,
            downloadStateUseCase: downloadState
        )
    }

    @Test func pushAfterASaveTagsTheStateWithTheEmulator() async throws {
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))

        let outcome = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: .deltaCore)

        guard case .uploaded = outcome else { Issue.record("expected upload, got \(outcome)"); return }
        #expect(uploadState.emulators == ["delta-ios"])
    }

    @Test func pushUpdatesTheKnownRowInPlace() async throws {
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        let oldContent = Data([0x01])
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: serverTime, contentHash: SaveContentHash.of(oldContent)
        ))
        try store.writeState(romId: 1, slot: 0, data: Data([0x02]))
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: serverTime)]

        _ = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: .deltaCore)

        #expect(updateState.emulators == ["delta-ios"])
        #expect(uploadState.emulators.isEmpty)
    }

    /// RomM 5.5 answers 409 for a state a sync channel holds. A second row
    /// would not help, so the slot reports that instead of a generic failure.
    @Test func pushReportsAStateHeldBySyncChannelWithoutUploadingASecondRow() async throws {
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: serverTime, contentHash: SaveContentHash.of(Data([0x01]))
        ))
        try store.writeState(romId: 1, slot: 0, data: Data([0x02]))
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: serverTime)]
        updateState.error = APIClientError.conflict("held by a sync channel")

        let outcome = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: .deltaCore)

        guard case .heldBySyncChannel = outcome else { Issue.record("expected heldBySyncChannel, got \(outcome)"); return }
        #expect(uploadState.emulators.isEmpty)
    }

    /// Only an update can hit a held row, a 409 on a fresh upload stays a plain failure.
    @Test func aConflictOnAFreshUploadIsAPlainFailure() async throws {
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))
        uploadState.error = APIClientError.conflict("conflict")

        let outcome = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: .deltaCore)

        guard case .failed = outcome else { Issue.record("expected failed, got \(outcome)"); return }
    }

    /// Even when the server clock runs ahead and its differing content looks
    /// newer, the save the player just made is not replaced.
    @Test func pushAfterASaveNeverDownloadsOverIt() async throws {
        let now = Date()
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: now.addingTimeInterval(-3_600), contentHash: SaveContentHash.of(Data([0x01]))
        ))
        try store.writeState(romId: 1, slot: 0, data: Data([0x02]))
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: now.addingTimeInterval(3_600))]
        downloadState.data = Data([0x03])

        _ = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: .deltaCore)

        #expect(try store.readState(romId: 1, slot: 0) == Data([0x02]))
    }

    @Test func pullReplacesTheThumbnailOfAnOverwrittenState() async throws {
        let now = Date()
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))
        try store.setStateModifiedAt(romId: 1, slot: 0, date: now.addingTimeInterval(-3_600))
        try store.writeThumbnail(romId: 1, slot: 0, data: Data([0xFF]))
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: now)]
        downloadState.data = Data([0x02])

        _ = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: nil)

        #expect(try store.readState(romId: 1, slot: 0) == Data([0x02]))
        #expect(try store.readThumbnail(romId: 1, slot: 0) == nil)
    }

    @Test func failedCompareDownloadLeavesLocalStateAndBaselineAlone() async throws {
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: Date())]

        let outcomes = await makeCoordinator().syncStates(romId: 1, mode: .bidirectional, scope: nil)

        guard case .failed = outcomes.first else { Issue.record("expected failure, got \(outcomes)"); return }
        #expect(try store.readState(romId: 1, slot: 0) == Data([0x01]))
        #expect(try store.readStateBaseline(romId: 1, slot: 0) == nil)
        #expect(uploadState.emulators.isEmpty)
    }

    @Test func pushDoesNotCreateASecondRowWhenTheServerCannotBeListed() async throws {
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))
        listStates.error = URLError(.timedOut)

        let outcome = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: .deltaCore)

        guard case .failed = outcome else { Issue.record("expected failure, got \(outcome)"); return }
        #expect(uploadState.emulators.isEmpty)
        #expect(updateState.emulators.isEmpty)
    }

    // MARK: - statusSummary

    @Test func statusSummaryReportsInSyncWhenNothingHasChanged() async throws {
        let now = Date()
        let content = Data([0x01])
        try store.writeState(romId: 1, slot: 0, data: content)
        try store.setStateModifiedAt(romId: 1, slot: 0, date: now)
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: now, contentHash: SaveContentHash.of(content)
        ))
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: now)]

        let status = await makeCoordinator().statusSummary(romId: 1, scope: nil)

        #expect(status == .inSync)
        #expect(uploadState.emulators.isEmpty)
        #expect(updateState.emulators.isEmpty)
    }

    @Test func statusSummaryReportsAPendingUploadForALocalOnlyState() async throws {
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))

        let status = await makeCoordinator().statusSummary(romId: 1, scope: nil)

        #expect(status == .pending(count: 1))
        #expect(uploadState.emulators.isEmpty)
    }

    @Test func statusSummaryReportsAPendingDownloadForAServerOnlyState() async throws {
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: Date())]

        let status = await makeCoordinator().statusSummary(romId: 1, scope: nil)

        #expect(status == .pending(count: 1))
        #expect(try store.readState(romId: 1, slot: 0) == nil)
        // A server-only slot is decided by first step alone: no content fetch needed.
        #expect(downloadState.callCount == 0)
    }

    /// A slot both sides touched since the last baseline cannot be told apart
    /// from "upload" or "download" without the server's content, which the
    /// peek never fetches: it counts as pending, same as any other change,
    /// and `syncSlot` (not this peek) is what actually resolves it.
    @Test func statusSummaryCountsANeedsServerContentSlotAsPendingWithoutFetchingIt() async throws {
        let baselineTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: baselineTime, contentHash: SaveContentHash.of(Data([0x00]))
        ))
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))
        try store.setStateModifiedAt(romId: 1, slot: 0, date: baselineTime.addingTimeInterval(3_600))
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: baselineTime.addingTimeInterval(7_200))]

        let status = await makeCoordinator().statusSummary(romId: 1, scope: nil)

        #expect(status == .pending(count: 1))
        #expect(downloadState.callCount == 0)
        #expect(try store.readState(romId: 1, slot: 0) == Data([0x01]))
        #expect(try store.readStateBaseline(romId: 1, slot: 0)?.serverId == 30)
    }

    @Test func statusSummaryReportsUnavailableWhenListingFailsAndALocalStateExists() async throws {
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))
        listStates.error = URLError(.timedOut)

        let status = await makeCoordinator().statusSummary(romId: 1, scope: nil)

        #expect(status == .unavailable)
    }

    @Test func statusSummaryReportsUnavailableWhenListingFailsWithNoLocalStateEither() async throws {
        listStates.error = URLError(.timedOut)

        let status = await makeCoordinator().statusSummary(romId: 1, scope: nil)

        #expect(status == .unavailable)
    }

    // MARK: - Save states per core (#268)

    private static let tvGambatte = StateCoreScope(
        emulatorTag: "libretro-gambatte_libretro_tvos", fileNameQualifier: "gambatte"
    )
    private static let tvPCSX = StateCoreScope(
        emulatorTag: "libretro-pcsx_rearmed_libretro_tvos", fileNameQualifier: "pcsx_rearmed"
    )

    @Test func pullLeavesAStateFromAnotherCoreAlone() async throws {
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: Date(), emulator: "delta-ios")]
        downloadState.data = Data([0x02])

        _ = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: Self.tvGambatte)

        #expect(downloadState.callCount == 0)
        #expect(try store.readState(romId: 1, slot: 0) == nil)
    }

    @Test func pullStillTakesAnUntaggedState() async throws {
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: Date())]
        downloadState.data = Data([0x02])

        _ = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: Self.tvGambatte)

        #expect(try store.readState(romId: 1, slot: 0) == Data([0x02]))
    }

    /// The iPhone and Apple TV builds of the same core share their states.
    @Test func pullTakesTheSameCoreFromTheOtherDevice() async throws {
        listStates.states = [makeState(
            id: 30, fileName: "slot0.state", updatedAt: Date(), emulator: "libretro-pcsx_rearmed_libretro_ios"
        )]
        downloadState.data = Data([0x02])

        _ = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: Self.tvPCSX)

        #expect(try store.readState(romId: 1, slot: 0) == Data([0x02]))
    }

    /// RomM 5.5 keys state rows by file name, so the TV must never write
    /// `slot0.state` next to the iPhone's DeltaCore state.
    @Test func pushNextToAnotherCoresStateWritesItsOwnRow() async throws {
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: Date(), emulator: "delta-ios")]

        let outcome = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: Self.tvGambatte)

        guard case .uploaded = outcome else { Issue.record("expected upload, got \(outcome)"); return }
        #expect(uploadState.fileNames == ["slot0.gambatte.state"])
        #expect(uploadState.emulators == ["libretro-gambatte_libretro_tvos"])
        #expect(updateState.emulators.isEmpty)
    }

    /// A shared core's slot can hold the other device's row. It stays
    /// theirs, this device uploads its own next to it.
    @Test func pushNeverUpdatesTheOtherDevicesRowOfASharedCore() async throws {
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: serverTime, contentHash: SaveContentHash.of(Data([0x01]))
        ))
        try store.writeState(romId: 1, slot: 0, data: Data([0x02]))
        listStates.states = [makeState(
            id: 30, fileName: "slot0.state", updatedAt: serverTime, emulator: "libretro-pcsx_rearmed_libretro_ios"
        )]

        _ = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: Self.tvPCSX)

        #expect(updateState.emulators.isEmpty)
        #expect(uploadState.fileNames == ["slot0.pcsx_rearmed.state"])
    }

    /// The other device's newer row wins the slot, but this device still
    /// updates its own row in place, so a 409 there reads as held by a
    /// sync channel instead of a plain failure.
    @Test func pushUpdatesItsOwnRowEvenWhenTheOtherDevicesRowIsNewer() async throws {
        let older = Date(timeIntervalSince1970: 1_700_000_000)
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: older.addingTimeInterval(60), contentHash: SaveContentHash.of(Data([0x01]))
        ))
        try store.writeState(romId: 1, slot: 0, data: Data([0x02]))
        listStates.states = [
            makeState(id: 31, fileName: "slot0.pcsx_rearmed.state", updatedAt: older,
                      emulator: "libretro-pcsx_rearmed_libretro_tvos"),
            makeState(id: 30, fileName: "slot0.state", updatedAt: older.addingTimeInterval(60),
                      emulator: "libretro-pcsx_rearmed_libretro_ios")
        ]
        updateState.error = APIClientError.conflict("held by a sync channel")

        let outcome = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: Self.tvPCSX)

        guard case .heldBySyncChannel = outcome else { Issue.record("expected heldBySyncChannel, got \(outcome)"); return }
        #expect(uploadState.fileNames.isEmpty)
    }

    /// RomM 5.5 hands the row back with a timestamp tag in its name, which
    /// must still count as this device's own row.
    @Test func pushUpdatesItsOwnRowWhenTheServerTaggedItsName() async throws {
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 31, serverUpdatedAt: serverTime, contentHash: SaveContentHash.of(Data([0x01]))
        ))
        try store.writeState(romId: 1, slot: 0, data: Data([0x02]))
        listStates.states = [makeState(
            id: 31, fileName: "slot0.pcsx_rearmed [2026-12-12_09-30-28-354].state", updatedAt: serverTime,
            emulator: "libretro-pcsx_rearmed_libretro_tvos"
        )]

        _ = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: Self.tvPCSX)

        #expect(updateState.emulators == ["libretro-pcsx_rearmed_libretro_tvos"])
        #expect(uploadState.fileNames.isEmpty)
    }

    @Test func theNewerOfTwoRowsForTheSameSlotWins() async throws {
        let older = Date(timeIntervalSince1970: 1_700_000_000)
        listStates.states = [
            makeState(id: 31, fileName: "slot0.pcsx_rearmed.state", updatedAt: older.addingTimeInterval(60),
                      emulator: "libretro-pcsx_rearmed_libretro_tvos"),
            makeState(id: 30, fileName: "slot0.state", updatedAt: older,
                      emulator: "libretro-pcsx_rearmed_libretro_ios")
        ]

        let bySlot = StateSyncCoordinator.newestBySlot(listStates.states, slotByStateId: [30: 0, 31: 0])

        #expect(bySlot[0]?.id == 31)
    }

    @Test func statusSummaryIgnoresAnotherCoresState() async throws {
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: Date(), emulator: "delta-ios")]

        let status = await makeCoordinator().statusSummary(romId: 1, scope: Self.tvGambatte)

        #expect(status == .inSync)
    }

    // MARK: - Provenance (issue #296)

    @Test func uploadLeavesTheSlotUnmarked() async throws {
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))

        _ = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: .deltaCore)

        #expect(store.isStateFromOtherEmulator(romId: 1, slot: 0) == false)
    }

    @Test func pullingAForeignNamedStateMarksIt() async throws {
        listStates.states = [makeState(id: 30, fileName: "Chrono Trigger (USA).state", updatedAt: Date())]
        downloadState.data = Data([0x02])

        // A single unnamed candidate lands on the first free slot, 0.
        _ = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: nil)

        #expect(store.isStateFromOtherEmulator(romId: 1, slot: 0) == true)
    }

    @Test func pullingASlotNamedStateTaggedByAnotherEmulatorMarksIt() async throws {
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: Date(), emulator: "RetroArch")]
        downloadState.data = Data([0x02])

        _ = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: nil)

        #expect(try store.readState(romId: 1, slot: 0) == Data([0x02]))
        #expect(store.isStateFromOtherEmulator(romId: 1, slot: 0) == true)
    }

    @Test func pullingOurOwnStateLeavesItUnmarked() async throws {
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: Date(), emulator: "delta-ios")]
        downloadState.data = Data([0x02])

        _ = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: nil)

        #expect(try store.readState(romId: 1, slot: 0) == Data([0x02]))
        #expect(store.isStateFromOtherEmulator(romId: 1, slot: 0) == false)
    }

    /// Same bytes on both sides and no baseline yet: only the baseline is
    /// written, but the bytes still came from the foreign row.
    @Test func matchingContentFromAForeignRowMarksTheSlot() async throws {
        let content = Data([0x02])
        try store.writeState(romId: 1, slot: 0, data: content)
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: Date(), emulator: "RetroArch")]
        downloadState.data = content

        let outcome = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: .deltaCore)

        guard case .recordedBaseline = outcome else { Issue.record("expected recordedBaseline, got \(outcome)"); return }
        #expect(store.isStateFromOtherEmulator(romId: 1, slot: 0) == true)
    }

    /// Devices that pulled a foreign state before the mark existed: a sync
    /// that finds nothing else to do still learns it from the server row.
    @Test func backfillMarksAnUnchangedSlotPulledBeforeTheMarkExisted() async throws {
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        let content = Data([0x01])
        try store.writeState(romId: 1, slot: 0, data: content)
        try store.setStateModifiedAt(romId: 1, slot: 0, date: serverTime)
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: serverTime, contentHash: SaveContentHash.of(content)
        ))
        listStates.states = [makeState(id: 30, fileName: "slot0.state", updatedAt: serverTime, emulator: "RetroArch")]

        let outcome = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: .deltaCore)

        guard case .skipped = outcome else { Issue.record("expected skipped (nothing changed), got \(outcome)"); return }
        #expect(store.isStateFromOtherEmulator(romId: 1, slot: 0) == true)
        #expect(uploadState.emulators.isEmpty)
        #expect(updateState.emulators.isEmpty)
    }

    /// A web-player row has no slot name, so it is never overwritten and keeps
    /// matching the baseline. The player's own save over it must stay unmarked.
    @Test func backfillLeavesAnOwnSaveOverAForeignRowUnmarked() async throws {
        let serverTime = Date(timeIntervalSince1970: 1_700_000_000)
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: serverTime, contentHash: SaveContentHash.of(Data([0x01]))
        ))
        try store.writeState(romId: 1, slot: 0, data: Data([0x02]))
        listStates.states = [makeState(id: 30, fileName: "Chrono Trigger (USA).state", updatedAt: serverTime)]

        _ = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: .deltaCore)

        #expect(store.isStateFromOtherEmulator(romId: 1, slot: 0) == false)
    }
}
