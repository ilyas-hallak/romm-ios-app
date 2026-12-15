import Foundation
import Testing
@testable import romm

private final class FindChannelStub: PFindStateChannelUseCase, @unchecked Sendable {
    var target = StateChannelTarget(romFileId: 11, channel: nil)
    var error: Error?

    func execute(romId: Int, deviceId: String?) async throws -> StateChannelTarget {
        if let error { throw error }
        return target
    }
}

private final class PushSnapshotSpy: PPushSnapshotUseCase, @unchecked Sendable {
    private(set) var manifests: [SnapshotManifest] = []
    private(set) var parts: [[SnapshotStatePart]] = []
    var result: SnapshotPushResult?
    var error: Error?

    func execute(manifest: SnapshotManifest, parts: [SnapshotStatePart], deviceId: String?) async throws -> SnapshotPushResult {
        manifests.append(manifest)
        self.parts.append(parts)
        if let error { throw error }
        if let result { return result }
        // Echo the push back as the new current, state ids counting from 100.
        var states: [String: [String: SnapshotStateSchema]] = [:]
        var nextId = 100
        for (core, slots) in manifest.states {
            for (slot, hash) in slots.sorted(by: { $0.key < $1.key }) {
                states[core, default: [:]][slot] = SnapshotStateSchema(id: nextId, fileName: "\(slot).state", contentHash: hash)
                nextId += 1
            }
        }
        return .stored(snapshot(id: 8, states: states))
    }
}

private final class DownloadStateStub: PDownloadStateUseCase, @unchecked Sendable {
    var dataById: [Int: Data] = [:]
    private(set) var requestedIds: [Int] = []

    func execute(id: Int) async throws -> Data {
        requestedIds.append(id)
        guard let data = dataById[id] else { throw URLError(.fileDoesNotExist) }
        return data
    }
}

private final class SyncDeviceStub: PSyncDeviceRepository, @unchecked Sendable {
    var snapshotsAvailable = true

    func syncAPIAvailability() async -> SyncAPIAvailability { .available }
    func snapshotSyncAvailable() async -> Bool { snapshotsAvailable }
    func deviceId() async -> String? { "device-1" }
    func forgetDevice() {}
    func completeSyncSession(sessionId: String, operationsCompleted: Int, operationsFailed: Int) async throws {}
}

private let snapshotTime = Date(timeIntervalSince1970: 1_700_000_000)

private func snapshot(id: Int, states: [String: [String: SnapshotStateSchema]]) -> SnapshotSchema {
    SnapshotSchema(id: id, kind: "channel", channelId: "chan", createdAt: snapshotTime, states: states)
}

private func channel(current: SnapshotSchema?) -> ChannelSchema {
    ChannelSchema(id: "chan", label: "battery", isOwn: true, romFileId: 11, currentSnapshotId: current?.id, current: current)
}

@MainActor
struct SnapshotStateSyncCoordinatorTests {
    private let findChannel = FindChannelStub()
    private let push = PushSnapshotSpy()
    private let download = DownloadStateStub()
    private let syncDevice = SyncDeviceStub()
    private let store: LocalSaveStoreRepository = {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnapshotStateSyncCoordinatorTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return LocalSaveStoreRepository(rootDirectory: dir)
    }()

    private func makeCoordinator() -> SnapshotStateSyncCoordinator {
        SnapshotStateSyncCoordinator(
            saveStore: store,
            syncDevice: syncDevice,
            findChannelUseCase: findChannel,
            pushSnapshotUseCase: push,
            downloadStateUseCase: download
        )
    }

    private func useCurrent(_ states: [String: [String: SnapshotStateSchema]]) {
        findChannel.target = StateChannelTarget(romFileId: 11, channel: channel(current: snapshot(id: 7, states: states)))
    }

    @Test func pushAfterASaveLandsOnTheCurrentSnapshotAndCarriesOtherSlots() async throws {
        let data = Data([0x01, 0x02])
        try store.writeState(romId: 1, slot: 0, data: data)
        useCurrent(["delta-ios": ["slot1": SnapshotStateSchema(id: 5, fileName: "slot1.state", contentHash: "bbb")]])

        let outcome = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: .deltaCore)

        guard case .uploaded = outcome else { Issue.record("expected upload, got \(outcome)"); return }
        let manifest = try #require(push.manifests.first)
        #expect(manifest.channelId == "chan")
        #expect(manifest.label == nil)
        #expect(manifest.expectedCurrentId == 7)
        #expect(manifest.parentSnapshotId == 7)
        #expect(manifest.romFileId == 11)
        #expect(manifest.states == ["delta-ios": ["slot0": SaveContentHash.of(data), "slot1": "bbb"]])
        #expect(push.parts.first?.map(\.slot) == ["slot0"])
        let baseline = try #require(try store.readStateBaseline(romId: 1, slot: 0))
        #expect(baseline.contentHash == SaveContentHash.of(data))
        #expect(baseline.serverId == 100)
    }

    private static let tvPCSX = StateCoreScope(emulatorTag: "libretro-pcsx_rearmed_libretro_tvos", fileNameQualifier: "pcsx_rearmed")
    private static let iPhonePCSX = "libretro-pcsx_rearmed_libretro_ios"

    /// The Apple TV pulls the iPhone build's state of its own core, never a
    /// DeltaCore state it cannot load.
    @Test func pullWithACoreScopeTakesOnlyStatesThatCoreCanLoad() async throws {
        let remote = Data([0x09])
        useCurrent([
            Self.iPhonePCSX: ["slot0": SnapshotStateSchema(id: 6, fileName: "slot0.state", contentHash: SaveContentHash.of(remote))],
            "delta-ios": ["slot1": SnapshotStateSchema(id: 7, fileName: "slot1.state", contentHash: "ddd")]
        ])
        download.dataById[6] = remote

        let outcomes = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: Self.tvPCSX)

        #expect(outcomes.count == 1)
        #expect(download.requestedIds == [6])
        #expect(try store.readState(romId: 1, slot: 0) == remote)
        #expect(try store.readState(romId: 1, slot: 1) == nil)
    }

    @Test func pushWithACoreScopeWritesUnderTheCoreTheSlotIsFiledUnder() async throws {
        let data = Data([0x01])
        try store.writeState(romId: 1, slot: 0, data: data)
        try store.writeState(romId: 1, slot: 3, data: Data([0x02]))
        useCurrent([Self.iPhonePCSX: ["slot0": SnapshotStateSchema(id: 6, fileName: "slot0.state", contentHash: "old")]])

        _ = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: Self.tvPCSX)
        _ = await makeCoordinator().syncSlot(romId: 1, slot: 3, scope: Self.tvPCSX)

        #expect(push.manifests.first?.states == [Self.iPhonePCSX: ["slot0": SaveContentHash.of(data)]])
        #expect(push.manifests.first?.emulator == Self.tvPCSX.emulatorTag)
        #expect(push.manifests.last?.states.keys.sorted() == [Self.tvPCSX.emulatorTag])
    }

    @Test func firstPushIntoAGameWithoutChannelCreatesTheBatteryChannel() async throws {
        try store.writeState(romId: 1, slot: 2, data: Data([0x03]))

        _ = await makeCoordinator().syncSlot(romId: 1, slot: 2, scope: .deltaCore)

        let manifest = try #require(push.manifests.first)
        #expect(manifest.channelId == nil)
        #expect(manifest.label == "battery")
        #expect(manifest.expectedCurrentId == nil)
        #expect(manifest.parentSnapshotId == nil)
    }

    @Test func aPushStoredAsBranchIsReportedAndLeavesTheBaselineAlone() async throws {
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))
        useCurrent([:])
        let branch = snapshot(id: 9, states: [:])
        push.result = .branched(current: snapshot(id: 8, states: [:]), branch: branch)

        let outcome = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: .deltaCore)

        guard case .keptAsBranch = outcome else { Issue.record("expected keptAsBranch, got \(outcome)"); return }
        #expect(try store.readStateBaseline(romId: 1, slot: 0) == nil)
    }

    @Test func aPushThatThrowsIsReportedAndLeavesTheBaselineAlone() async throws {
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))
        useCurrent([:])
        push.error = URLError(.badServerResponse)

        let outcome = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: .deltaCore)

        guard case .failed = outcome else { Issue.record("expected failed, got \(outcome)"); return }
        #expect(try store.readStateBaseline(romId: 1, slot: 0) == nil)
    }

    @Test func aServerEntryWithoutAHashIsResolvedByDownloadingTheBytes() async throws {
        let remote = Data([0x09, 0x09])
        useCurrent(["delta-ios": ["slot0": SnapshotStateSchema(id: 6, fileName: "slot0.state", contentHash: nil)]])
        download.dataById[6] = remote

        let outcomes = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: .deltaCore)

        guard case .downloaded = outcomes.first else { Issue.record("expected downloaded, got \(outcomes)"); return }
        #expect(download.requestedIds == [6])
        #expect(try store.readState(romId: 1, slot: 0) == remote)
    }

    @Test func aServerEntryWithoutAHashFailsWhenTheDownloadFails() async throws {
        useCurrent(["delta-ios": ["slot0": SnapshotStateSchema(id: 6, fileName: "slot0.state", contentHash: nil)]])

        let outcomes = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: .deltaCore)

        guard case .failed(let message) = outcomes.first else { Issue.record("expected failed, got \(outcomes)"); return }
        #expect(message.contains("could not fetch server state"))
    }

    @Test func downloadFailsWhenTheServerStateCannotBeFetched() async throws {
        useCurrent(["delta-ios": ["slot0": SnapshotStateSchema(id: 6, fileName: "slot0.state", contentHash: "aaa")]])

        let outcomes = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: .deltaCore)

        guard case .failed = outcomes.first else { Issue.record("expected failed, got \(outcomes)"); return }
        #expect(try store.readState(romId: 1, slot: 0) == nil)
    }

    @Test func aSessionPushNeverDownloadsAServerChange() async throws {
        let local = Data([0x01])
        try store.writeState(romId: 1, slot: 0, data: local)
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 5, serverUpdatedAt: snapshotTime, contentHash: SaveContentHash.of(local)
        ))
        useCurrent(["delta-ios": ["slot0": SnapshotStateSchema(id: 6, fileName: "slot0.state", contentHash: "other")]])

        let outcome = await makeCoordinator().syncSlot(romId: 1, slot: 0, scope: .deltaCore)

        guard case .skipped = outcome else { Issue.record("expected skipped, got \(outcome)"); return }
        #expect(push.manifests.isEmpty)
        #expect(download.requestedIds.isEmpty)
    }

    @Test func pullDownloadsAServerChangeAndNeverPushes() async throws {
        let local = Data([0x01])
        let remote = Data([0x09, 0x09])
        try store.writeState(romId: 1, slot: 0, data: local)
        try store.writeState(romId: 1, slot: 1, data: Data([0x07]))
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 5, serverUpdatedAt: snapshotTime, contentHash: SaveContentHash.of(local)
        ))
        useCurrent(["delta-ios": ["slot0": SnapshotStateSchema(id: 6, fileName: "slot0.state", contentHash: SaveContentHash.of(remote))]])
        download.dataById[6] = remote

        let outcomes = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: .deltaCore)

        #expect(outcomes.count == 2)
        #expect(try store.readState(romId: 1, slot: 0) == remote)
        #expect(try store.readStateBaseline(romId: 1, slot: 0)?.serverId == 6)
        #expect(push.manifests.isEmpty)
    }

    @Test func identicalContentOnlyRecordsTheBaseline() async throws {
        let data = Data([0x05])
        try store.writeState(romId: 1, slot: 0, data: data)
        useCurrent(["delta-ios": ["slot0": SnapshotStateSchema(id: 6, fileName: "slot0.state", contentHash: SaveContentHash.of(data))]])

        let outcomes = await makeCoordinator().syncStates(romId: 1, mode: .bidirectional, scope: nil)

        guard case .recordedBaseline = outcomes.first else { Issue.record("expected recordedBaseline, got \(outcomes)"); return }
        #expect(download.requestedIds.isEmpty)
        #expect(push.manifests.isEmpty)
    }

    @Test func manualSyncPushesAllChangedSlotsInOneSnapshot() async throws {
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))
        try store.writeState(romId: 1, slot: 3, data: Data([0x03]))
        useCurrent(["delta-ios": ["slot5": SnapshotStateSchema(id: 6, fileName: "slot5.state", contentHash: "fff")]])
        download.dataById[6] = Data([0x05])

        let outcomes = await makeCoordinator().syncStates(romId: 1, mode: .bidirectional, scope: nil)

        #expect(push.manifests.count == 1)
        #expect(push.parts.first?.map(\.slot).sorted() == ["slot0", "slot3"])
        #expect(push.manifests.first?.states["delta-ios"]?["slot5"] == "fff")
        #expect(outcomes.count == 3)
    }

    @Test func manualSyncKeepsAStateLocalWhenNoCoreIsKnown() async throws {
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))

        let outcomes = await makeCoordinator().syncStates(romId: 1, mode: .bidirectional, scope: nil)

        guard case .skipped = outcomes.first else { Issue.record("expected skipped, got \(outcomes)"); return }
        #expect(push.manifests.isEmpty)
    }

    /// A manual sync also pulls libretro states, the native Genesis core
    /// must not get them as its own (issue #296).
    @Test func pullingALibretroStateMarksItAsFromAnotherEmulator() async throws {
        useCurrent(["libretro-genesis_plus_gx_libretro_tvos": ["slot0": SnapshotStateSchema(id: 6, fileName: "slot0.state", contentHash: "aaa")]])
        download.dataById[6] = Data([0x09])

        _ = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, emulator: nil)

        #expect(try store.readState(romId: 1, slot: 0) == Data([0x09]))
        #expect(store.isStateFromOtherEmulator(romId: 1, slot: 0) == true)
    }

    @Test func pullingANativeStateLeavesItUnmarked() async throws {
        useCurrent(["delta-ios": ["slot0": SnapshotStateSchema(id: 6, fileName: "slot0.state", contentHash: "aaa")]])
        download.dataById[6] = Data([0x09])

        _ = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, emulator: nil)

        #expect(try store.readState(romId: 1, slot: 0) == Data([0x09]))
        #expect(store.isStateFromOtherEmulator(romId: 1, slot: 0) == false)
    }

    @Test func theWebPlayersStatesAreLeftAlone() async throws {
        useCurrent(["mgba": ["slot0": SnapshotStateSchema(id: 6, fileName: "slot0.state", contentHash: "aaa")]])

        let outcomes = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: nil)

        #expect(outcomes.isEmpty)
        #expect(download.requestedIds.isEmpty)
    }

    @Test func anUnreadableChannelFailsOnlyWhenThereIsSomethingLocal() async throws {
        findChannel.error = URLError(.notConnectedToInternet)
        #expect(await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: nil).isEmpty)

        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))
        let outcomes = await makeCoordinator().syncStates(romId: 1, mode: .pullOnly, scope: nil)
        guard case .failed = outcomes.first else { Issue.record("expected failed, got \(outcomes)"); return }
    }

    @Test func statusSummaryCountsPendingSlotsWithoutTransfers() async throws {
        let data = Data([0x05])
        try store.writeState(romId: 1, slot: 0, data: data)
        useCurrent(["delta-ios": [
            "slot0": SnapshotStateSchema(id: 6, fileName: "slot0.state", contentHash: SaveContentHash.of(data)),
            "slot1": SnapshotStateSchema(id: 7, fileName: "slot1.state", contentHash: "bbb")
        ]])

        let status = await makeCoordinator().statusSummary(romId: 1, scope: nil)

        #expect(status == .pending(count: 1))
        #expect(download.requestedIds.isEmpty)
        #expect(push.manifests.isEmpty)
    }
}

@MainActor
struct VersionGatedStateSyncCoordinatorTests {
    private final class Recorder: PStateSyncCoordinator, @unchecked Sendable {
        private(set) var calls = 0
        func syncStates(romId: Int, mode: StateSyncCoordinator.Mode, scope: StateCoreScope?) async -> [StateSyncCoordinator.SlotOutcome] {
            calls += 1
            return []
        }
        func syncSlot(romId: Int, slot: Int, scope: StateCoreScope) async -> StateSyncCoordinator.SlotOutcome {
            calls += 1
            return .skipped
        }
        func statusSummary(romId: Int, scope: StateCoreScope?) async -> StateSyncCoordinator.StateSyncStatus {
            calls += 1
            return .inSync
        }
    }

    @Test func routesBySnapshotAvailabilityOnEveryCall() async {
        let legacy = Recorder()
        let snapshots = Recorder()
        let device = SyncDeviceStub()
        let gate = VersionGatedStateSyncCoordinator(legacy: legacy, snapshots: snapshots, syncDevice: device)

        device.snapshotsAvailable = false
        _ = await gate.syncSlot(romId: 1, slot: 0, scope: .deltaCore)
        #expect(legacy.calls == 1 && snapshots.calls == 0)

        device.snapshotsAvailable = true
        _ = await gate.syncStates(romId: 1, mode: .pullOnly, scope: nil)
        _ = await gate.statusSummary(romId: 1, scope: nil)
        #expect(legacy.calls == 1 && snapshots.calls == 2)
    }
}
