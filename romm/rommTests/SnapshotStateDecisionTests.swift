import Foundation
import Testing
@testable import romm

@MainActor
struct SnapshotStateDecisionTests {
    private let earlier = Date(timeIntervalSince1970: 1_000)
    private let later = Date(timeIntervalSince1970: 2_000)

    private func local(_ hash: String, at date: Date? = nil) -> SnapshotStateDecision.Local {
        .init(modifiedAt: date ?? earlier, contentHash: hash)
    }

    private func server(_ hash: String, at date: Date? = nil) -> SnapshotStateDecision.Server {
        .init(contentHash: hash, snapshotCreatedAt: date ?? earlier)
    }

    private func baseline(_ hash: String) -> StateSyncBaseline {
        StateSyncBaseline(serverId: 1, serverUpdatedAt: earlier, contentHash: hash)
    }

    @Test func emptyOnBothSidesDoesNothing() {
        #expect(SnapshotStateDecision.decide(local: nil, server: nil, baseline: nil) == .nothing)
    }

    @Test func onlyOnServerDownloads() {
        #expect(SnapshotStateDecision.decide(local: nil, server: server("a"), baseline: nil) == .download)
    }

    @Test func onlyLocalUploads() {
        #expect(SnapshotStateDecision.decide(local: local("a"), server: nil, baseline: nil) == .upload)
    }

    @Test func sameContentWithCurrentBaselineDoesNothing() {
        #expect(SnapshotStateDecision.decide(local: local("a"), server: server("a"), baseline: baseline("a")) == .nothing)
    }

    @Test func sameContentWithStaleBaselineOnlyRecordsIt() {
        #expect(SnapshotStateDecision.decide(local: local("a"), server: server("a"), baseline: nil) == .recordBaselineOnly)
        #expect(SnapshotStateDecision.decide(local: local("a"), server: server("a"), baseline: baseline("old")) == .recordBaselineOnly)
    }

    @Test func onlyLocalChangedUploadsEvenIfServerSnapshotIsNewer() {
        let action = SnapshotStateDecision.decide(
            local: local("new", at: earlier), server: server("base", at: later), baseline: baseline("base")
        )
        #expect(action == .upload)
    }

    @Test func onlyServerChangedDownloadsEvenIfLocalFileIsNewer() {
        let action = SnapshotStateDecision.decide(
            local: local("base", at: later), server: server("other", at: earlier), baseline: baseline("base")
        )
        #expect(action == .download)
    }

    @Test func bothChangedNewerWins() {
        #expect(SnapshotStateDecision.decide(
            local: local("mine", at: later), server: server("theirs", at: earlier), baseline: baseline("base")
        ) == .upload)
        #expect(SnapshotStateDecision.decide(
            local: local("mine", at: earlier), server: server("theirs", at: later), baseline: baseline("base")
        ) == .download)
    }

    @Test func noBaselineAndDifferentContentNewerWins() {
        #expect(SnapshotStateDecision.decide(
            local: local("mine", at: later), server: server("theirs", at: earlier), baseline: nil
        ) == .upload)
        #expect(SnapshotStateDecision.decide(
            local: local("mine", at: earlier), server: server("theirs", at: later), baseline: nil
        ) == .download)
        #expect(SnapshotStateDecision.decide(
            local: local("mine", at: earlier), server: server("theirs", at: earlier), baseline: nil
        ) == .nothing)
    }
}

@MainActor
struct SnapshotStateBankTests {
    private func state(_ id: Int, _ hash: String?) -> SnapshotStateSchema {
        SnapshotStateSchema(id: id, fileName: "s\(id).state", contentHash: hash)
    }

    private func snapshot(_ states: [String: [String: SnapshotStateSchema]]) -> SnapshotSchema {
        SnapshotSchema(id: 7, kind: "channel", channelId: "c", createdAt: Date(timeIntervalSince1970: 0), states: states)
    }

    @Test func readsOnlyOwnCoresAndSlotKeys() {
        let bank = SnapshotStateBank(snapshot: snapshot([
            "delta-ios": ["slot0": state(1, "a"), "auto": state(2, "b")],
            "mgba": ["slot1": state(3, "c")],
            "libretro-pcsx": ["slot2": state(4, "d")]
        ]), scope: nil)

        #expect(bank.snapshotId == 7)
        #expect(bank.entries.keys.sorted() == [0, 2])
        #expect(bank.entries[0] == .init(core: "delta-ios", stateId: 1, contentHash: "a"))
        #expect(bank.entries[2]?.core == "libretro-pcsx")
    }

    private func scope(_ tag: String) -> StateCoreScope {
        StateCoreScope(emulatorTag: tag, fileNameQualifier: nil)
    }

    @Test func sessionScopeNarrowsTheBank() {
        let bank = SnapshotStateBank(snapshot: snapshot([
            "delta-ios": ["slot0": state(1, "a")],
            "libretro-pcsx": ["slot1": state(2, "b")]
        ]), scope: scope("libretro-pcsx"))
        #expect(bank.entries.keys.sorted() == [1])
    }

    /// After a core switch both cores may hold slot 0; without a session
    /// nothing says which one the local file is, so the slot is left alone.
    @Test func aSlotTwoOwnCoresHoldIsLeftOutWithoutASession() {
        let snap = snapshot([
            "delta-ios": ["slot0": state(1, "a"), "slot1": state(2, "b")],
            "libretro-x": ["slot0": state(3, "c")]
        ])

        let manual = SnapshotStateBank(snapshot: snap, scope: nil)
        #expect(manual.entries.keys.sorted() == [1])
        #expect(manual.core(forUploadOf: 0, scope: nil) == nil)

        let session = SnapshotStateBank(snapshot: snap, scope: scope("libretro-x"))
        #expect(session.entries[0]?.stateId == 3)
    }

    /// The Apple TV loads what the iPhone build of the same libretro core
    /// wrote, and writes back under the core the slot is already filed under.
    @Test func otherPlatformBuildOfTheSameCoreIsShared() {
        let tv = scope("libretro-pcsx_rearmed_libretro_tvos")
        let bank = SnapshotStateBank(snapshot: snapshot([
            "libretro-pcsx_rearmed_libretro_ios": ["slot0": state(1, "a")],
            "libretro-mgba_libretro_ios": ["slot1": state(2, "b")],
            "delta-ios": ["slot2": state(3, "c")]
        ]), scope: tv)

        #expect(bank.entries.keys.sorted() == [0])
        #expect(bank.core(forUploadOf: 0, scope: tv) == "libretro-pcsx_rearmed_libretro_ios")
        #expect(bank.core(forUploadOf: 3, scope: tv) == "libretro-pcsx_rearmed_libretro_tvos")
    }

    @Test func ownBuildWinsASlotBothBuildsOfACoreHold() {
        let tv = scope("libretro-pcsx_rearmed_libretro_tvos")
        let bank = SnapshotStateBank(snapshot: snapshot([
            "libretro-pcsx_rearmed_libretro_ios": ["slot0": state(1, "a")],
            "libretro-pcsx_rearmed_libretro_tvos": ["slot0": state(2, "b")]
        ]), scope: tv)

        #expect(bank.entries[0]?.stateId == 2)
        #expect(bank.core(forUploadOf: 0, scope: tv) == "libretro-pcsx_rearmed_libretro_tvos")
    }

    @Test func emptyChannelHasNoSnapshot() {
        let bank = SnapshotStateBank(snapshot: nil, scope: .deltaCore)
        #expect(bank.snapshotId == nil)
        #expect(bank.entries.isEmpty)
    }

    @Test func uploadCorePrefersServerThenSessionThenOnlyOwnCore() {
        let single = SnapshotStateBank(snapshot: snapshot(["delta-ios": ["slot0": state(1, "a")]]), scope: nil)
        #expect(single.core(forUploadOf: 5, scope: scope("libretro-x")) == "libretro-x")
        #expect(single.core(forUploadOf: 0, scope: nil) == "delta-ios")
        #expect(single.core(forUploadOf: 5, scope: nil) == "delta-ios")

        let mixed = SnapshotStateBank(snapshot: snapshot([
            "delta-ios": ["slot0": state(1, "a")],
            "libretro-x": ["slot1": state(2, "b")]
        ]), scope: nil)
        #expect(mixed.core(forUploadOf: 5, scope: nil) == nil)
        #expect(SnapshotStateBank(snapshot: nil, scope: nil).core(forUploadOf: 0, scope: nil) == nil)
    }

    @Test func manifestCarriesEverySlotOfAnUploadedCore() {
        let bank = SnapshotStateBank(snapshot: snapshot([
            "delta-ios": ["slot0": state(1, "a"), "slot1": state(2, "b"), "custom": state(3, "c")],
            "mgba": ["auto": state(4, "d")]
        ]), scope: nil)

        let states = bank.manifestStates(uploading: ["delta-ios": ["slot1": "new", "slot4": "e"]])

        #expect(states == ["delta-ios": ["slot0": "a", "slot1": "new", "custom": "c", "slot4": "e"]])
    }

    @Test func manifestRefusesWhenACarriedSlotHasNoHash() {
        let bank = SnapshotStateBank(snapshot: snapshot([
            "delta-ios": ["slot0": state(1, nil)]
        ]), scope: nil)
        #expect(bank.manifestStates(uploading: ["delta-ios": ["slot1": "x"]]) == nil)
        #expect(bank.manifestStates(uploading: ["libretro-x": ["slot1": "x"]]) == ["libretro-x": ["slot1": "x"]])
    }
}
