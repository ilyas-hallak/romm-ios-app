import Foundation
import Testing
@testable import romm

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
        ]), emulator: nil)

        #expect(bank.snapshotId == 7)
        #expect(bank.entries.keys.sorted() == [0, 2])
        #expect(bank.entries[0] == .init(core: "delta-ios", stateId: 1, contentHash: "a"))
        #expect(bank.entries[2]?.core == "libretro-pcsx")
    }

    @Test func sessionEmulatorNarrowsTheBank() {
        let bank = SnapshotStateBank(snapshot: snapshot([
            "delta-ios": ["slot0": state(1, "a")],
            "libretro-pcsx": ["slot1": state(2, "b")]
        ]), emulator: "libretro-pcsx")
        #expect(bank.entries.keys.sorted() == [1])
    }

    /// After a core switch both cores may hold slot 0; without a session
    /// nothing says which one the local file is, so the slot is left alone.
    @Test func aSlotTwoOwnCoresHoldIsLeftOutWithoutASession() {
        let snap = snapshot([
            "delta-ios": ["slot0": state(1, "a"), "slot1": state(2, "b")],
            "libretro-x": ["slot0": state(3, "c")]
        ])

        let manual = SnapshotStateBank(snapshot: snap, emulator: nil)
        #expect(manual.entries.keys.sorted() == [1])
        #expect(manual.core(forUploadOf: 0, emulator: nil) == nil)

        let session = SnapshotStateBank(snapshot: snap, emulator: "libretro-x")
        #expect(session.entries[0]?.stateId == 3)
    }

    @Test func emptyChannelHasNoSnapshot() {
        let bank = SnapshotStateBank(snapshot: nil, emulator: "delta-ios")
        #expect(bank.snapshotId == nil)
        #expect(bank.entries.isEmpty)
    }

    @Test func uploadCorePrefersSessionThenServerThenOnlyOwnCore() {
        let single = SnapshotStateBank(snapshot: snapshot(["delta-ios": ["slot0": state(1, "a")]]), emulator: nil)
        #expect(single.core(forUploadOf: 5, emulator: "libretro-x") == "libretro-x")
        #expect(single.core(forUploadOf: 0, emulator: nil) == "delta-ios")
        #expect(single.core(forUploadOf: 5, emulator: nil) == "delta-ios")

        let mixed = SnapshotStateBank(snapshot: snapshot([
            "delta-ios": ["slot0": state(1, "a")],
            "libretro-x": ["slot1": state(2, "b")]
        ]), emulator: nil)
        #expect(mixed.core(forUploadOf: 5, emulator: nil) == nil)
        #expect(SnapshotStateBank(snapshot: nil, emulator: nil).core(forUploadOf: 0, emulator: nil) == nil)
    }

    @Test func manifestCarriesEverySlotOfAnUploadedCore() {
        let bank = SnapshotStateBank(snapshot: snapshot([
            "delta-ios": ["slot0": state(1, "a"), "slot1": state(2, "b"), "custom": state(3, "c")],
            "mgba": ["auto": state(4, "d")]
        ]), emulator: nil)

        let states = bank.manifestStates(uploading: ["delta-ios": ["slot1": "new", "slot4": "e"]])

        #expect(states == ["delta-ios": ["slot0": "a", "slot1": "new", "custom": "c", "slot4": "e"]])
    }

    @Test func manifestRefusesWhenACarriedSlotHasNoHash() {
        let bank = SnapshotStateBank(snapshot: snapshot([
            "delta-ios": ["slot0": state(1, nil)]
        ]), emulator: nil)
        #expect(bank.manifestStates(uploading: ["delta-ios": ["slot1": "x"]]) == nil)
        #expect(bank.manifestStates(uploading: ["libretro-x": ["slot1": "x"]]) == ["libretro-x": ["slot1": "x"]])
    }
}
