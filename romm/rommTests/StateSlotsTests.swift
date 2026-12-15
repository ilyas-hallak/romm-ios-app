import Testing
import Foundation
@testable import romm

struct StateSlotsTests {

    private func candidate(id: Int, fileName: String, updatedAt: Date) -> StateSlots.Candidate {
        StateSlots.Candidate(id: id, fileName: fileName, updatedAt: updatedAt)
    }

    // MARK: - Real slots

    @Test func recognisableSlotNameKeepsItsRealSlot() {
        let candidates = [candidate(id: 1, fileName: "slot3.state", updatedAt: Date())]
        let (slotByStateId, overflow) = StateSlots.assign(candidates)

        #expect(slotByStateId[1] == 3)
        #expect(overflow == 0)
    }

    // MARK: - Unnamed states get free slots without colliding

    @Test func unnamedStatesGetFreeSlotsWithoutCollidingWithRealOnes() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let candidates = [
            candidate(id: 1, fileName: "slot0.state", updatedAt: base),
            candidate(id: 2, fileName: "Chrono Trigger (USA).state", updatedAt: base.addingTimeInterval(1)),
            candidate(id: 3, fileName: "Chrono Trigger (USA) [2].state", updatedAt: base.addingTimeInterval(2))
        ]
        let (slotByStateId, overflow) = StateSlots.assign(candidates)

        #expect(slotByStateId[1] == 0)
        // Slot 0 is taken, so the unnamed states start from slot 1.
        #expect(slotByStateId[2] == 1)
        #expect(slotByStateId[3] == 2)
        #expect(overflow == 0)
    }

    // MARK: - Deterministic ordering

    @Test func assignmentIsDeterministicRegardlessOfInputOrder() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        let a = candidate(id: 10, fileName: "a.state", updatedAt: base)
        let b = candidate(id: 20, fileName: "b.state", updatedAt: base.addingTimeInterval(10))
        let c = candidate(id: 30, fileName: "c.state", updatedAt: base.addingTimeInterval(20))

        let (forward, _) = StateSlots.assign([a, b, c])
        let (shuffled, _) = StateSlots.assign([c, a, b])

        #expect(forward == shuffled)
    }

    @Test func tiedUpdatedAtBreaksTiesById() {
        let same = Date(timeIntervalSince1970: 1_700_000_000)
        // Same updatedAt, so ordering must fall back to id.
        let higherId = candidate(id: 2, fileName: "second.state", updatedAt: same)
        let lowerId = candidate(id: 1, fileName: "first.state", updatedAt: same)

        let (slotByStateId, _) = StateSlots.assign([higherId, lowerId])

        #expect(slotByStateId[1] == 0)
        #expect(slotByStateId[2] == 1)
    }

    // MARK: - Overflow beyond maxSlot

    @Test func overflowCountsCandidatesBeyondMaxSlot() {
        let base = Date(timeIntervalSince1970: 1_700_000_000)
        // maxSlot is 20, so slots 0...20 (21 total) are available. 23 unnamed
        // candidates should fill all 21 and leave 2 unassigned.
        let candidates = (0..<23).map {
            candidate(id: $0, fileName: "Unnamed \($0).state", updatedAt: base.addingTimeInterval(Double($0)))
        }
        let (slotByStateId, overflow) = StateSlots.assign(candidates)

        #expect(slotByStateId.count == 21)
        #expect(overflow == 2)
        // The earliest-updated candidates win the available slots.
        #expect(slotByStateId[0] == 0)
        #expect(slotByStateId[20] == 20)
        #expect(slotByStateId[21] == nil)
        #expect(slotByStateId[22] == nil)
    }

    // MARK: - fileName / slot(fromFileName:) are inverse

    @Test func fileNameAndSlotFromFileNameAreInverse() throws {
        for slot in [0, 1, 7, 20] {
            let fileName = StateSlots.fileName(slot: slot)
            let parsed = try #require(StateSlots.slot(fromFileName: fileName))
            #expect(parsed == slot)
        }
    }

    @Test func slotFromFileNameReturnsNilForAnUnrecognisableName() {
        #expect(StateSlots.slot(fromFileName: "Chrono Trigger (USA).state") == nil)
    }

    // MARK: - RomM 5.5 server tags

    @Test func aTaggedSlotNameStillMapsToItsSlot() {
        #expect(StateSlots.slot(fromFileName: "slot0 [2026-12-12_09-30-28-354].state") == 0)
    }

    @Test func aTaggedSlotNameKeepsItsRealSlotWhenAssigned() {
        let candidates = [candidate(id: 1, fileName: "slot0 [2026-12-12_09-30-28-354].state", updatedAt: Date())]
        let (slotByStateId, overflow) = StateSlots.assign(candidates)

        #expect(slotByStateId[1] == 0)
        #expect(overflow == 0)
    }

    @Test func stripServerTagRemovesATagBeforeTheExtension() {
        #expect(StateSlots.stripServerTag("slot0 [2026-12-12_09-30-28-354].state") == "slot0.state")
    }

    @Test func stripServerTagRemovesATagFromAStem() {
        #expect(StateSlots.stripServerTag("slot0 [2026-12-12_09-30-28-354]") == "slot0")
    }

    @Test func stripServerTagLeavesAnUntaggedNameUnchanged() {
        #expect(StateSlots.stripServerTag("slot0.state") == "slot0.state")
    }

    @Test func aNonSlotTaggedNameStillGetsASyntheticSlot() {
        let candidates = [candidate(id: 1, fileName: "Chrono Trigger (USA) [2026-05-06 10-00-00].state", updatedAt: Date())]
        let (slotByStateId, overflow) = StateSlots.assign(candidates)

        #expect(StateSlots.slot(fromFileName: "Chrono Trigger (USA) [2026-05-06 10-00-00].state") == nil)
        #expect(slotByStateId[1] == 0)
        #expect(overflow == 0)
    }

    // MARK: - Server tag and core qualifier together

    @Test(arguments: [
        ("slot4.state", 4),
        ("slot4 [2026-12-12_09-30-28-354].state", 4),
        ("slot4.pcsx_rearmed.state", 4),
        ("slot4.pcsx_rearmed [2026-12-12_09-30-28-354].state", 4),
        ("slot4 [2026-12-12_09-30-28-354].pcsx_rearmed.state", 4),
        ("slot12.gambatte [2026-12-12_09-30-28-354].state", 12),
        ("Chrono Trigger (USA).pcsx_rearmed [2026-12-12_09-30-28-354].state", nil)
    ] as [(String, Int?)])
    func slotFromFileNameHandlesEveryTagAndQualifierCombination(name: String, slot: Int?) {
        #expect(StateSlots.slot(fromFileName: name) == slot)
    }

    @Test func aTaggedQualifiedNameKeepsItsRealSlotWhenAssigned() {
        let candidates = [
            candidate(id: 1, fileName: "slot2.pcsx_rearmed [2026-12-12_09-30-28-354].state", updatedAt: Date()),
            candidate(id: 2, fileName: "Some save.state", updatedAt: Date())
        ]
        let (slotByStateId, _) = StateSlots.assign(candidates)

        #expect(slotByStateId[1] == 2)
        #expect(slotByStateId[2] == 0)
    }

    // MARK: - isFromOtherEmulator

    @Test func ownSnapshotUploadIsNotForeign() {
        #expect(StateSlots.isFromOtherEmulator(fileName: "slot0 [2026-12-12_09-30-28-354].state", emulator: "delta-ios") == false)
    }

    @Test func webPlayerUploadIsForeign() {
        #expect(StateSlots.isFromOtherEmulator(fileName: "Aladdin (E) [2025-12-29 12-13-15-221].state", emulator: "mgba") == true)
    }

    /// The Delta cores can't read a libretro state, even one this app wrote.
    @Test func libretroUploadIsForeign() {
        #expect(StateSlots.isFromOtherEmulator(fileName: "slot0.pcsx_rearmed.state", emulator: "libretro-pcsx_rearmed_libretro_tvos") == true)
    }

    @Test func oldUntaggedUploadIsNotForeign() {
        #expect(StateSlots.isFromOtherEmulator(fileName: "slot0.state", emulator: nil) == false)
    }

    @Test func untaggedRowWithoutASlotNameIsForeign() {
        #expect(StateSlots.isFromOtherEmulator(fileName: "Chrono Trigger (USA) [2025-12-29 12-13-15-221].state", emulator: nil) == true)
    }
}
