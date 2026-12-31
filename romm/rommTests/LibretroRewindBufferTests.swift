import Foundation
import Testing
@testable import romm

struct LibretroStateDeltaTests {
    @Test func roundTripsIdenticalStates() {
        let state = Data((0..<4096).map { UInt8($0 % 256) })
        let delta = LibretroStateDelta.encode(state, state)
        #expect(LibretroStateDelta.decode(delta, into: state) == state)
    }

    @Test func identicalStatesEncodeToNothing() {
        let state = Data(repeating: 0x42, count: 4096)
        #expect(LibretroStateDelta.encode(state, state).isEmpty)
    }

    @Test func roundTripsScatteredChanges() {
        var a = [UInt8](repeating: 0, count: 10_000)
        for i in stride(from: 0, to: a.count, by: 7) { a[i] = UInt8(i % 256) }
        var b = a
        for i in [3, 100, 101, 102, 5_000, 9_999] { b[i] = b[i] &+ 1 }
        let aData = Data(a), bData = Data(b)

        let delta = LibretroStateDelta.encode(aData, bData)
        #expect(LibretroStateDelta.decode(delta, into: aData) == bData)
        // XOR is symmetric: the same delta walks the other direction too.
        #expect(LibretroStateDelta.decode(delta, into: bData) == aData)
    }

    /// The encoder skips unchanged blocks, so changes around their borders are
    /// where it could go wrong.
    @Test(arguments: [0..<1, 255..<257, 250..<800, 256..<512, 999..<1000, 0..<1000])
    func roundTripsChangesAcrossBlockBorders(changed: Range<Int>) {
        let a = Data(repeating: 0x42, count: 1000)
        var b = a
        for i in changed { b[i] = 0x17 }
        let delta = LibretroStateDelta.encode(a, b)
        #expect(LibretroStateDelta.decode(delta, into: a) == b)
        #expect(LibretroStateDelta.decode(delta, into: b) == a)
    }

    @Test func compressesLargeMostlyUnchangedStates() {
        // Stands in for two PS1 save states a few core frames apart: a large
        // buffer where only a small, contiguous region actually changed.
        var a = [UInt8](repeating: 0xAA, count: 5_000_000)
        var b = a
        for i in 1_000_000..<1_000_100 { b[i] = b[i] &+ 1 }
        let delta = LibretroStateDelta.encode(Data(a), Data(b))
        #expect(delta.count < a.count / 100)
    }

    @Test func emptyStatesRoundTrip() {
        let empty = Data()
        #expect(LibretroStateDelta.decode(LibretroStateDelta.encode(empty, empty), into: empty) == empty)
    }
}

struct LibretroRewindBufferTests {
    @Test func startsEmpty() {
        let buffer = LibretroRewindBuffer(maxBytes: 1_000)
        #expect(buffer.isEmpty)
        #expect(buffer.count == 0)
    }

    @Test func pushIncreasesCountAndSize() {
        var buffer = LibretroRewindBuffer(maxBytes: 1_000)
        buffer.push(Data(repeating: 1, count: 10))
        buffer.push(Data(repeating: 2, count: 20))
        #expect(buffer.count == 2)
        #expect(buffer.totalBytes == 30)
    }

    @Test func popsMostRecentFirst() {
        var buffer = LibretroRewindBuffer(maxBytes: 1_000)
        let a = Data([0x01]), b = Data([0x02]), c = Data([0x03])
        buffer.push(a)
        buffer.push(b)
        buffer.push(c)
        #expect(buffer.popLast() == c)
        #expect(buffer.popLast() == b)
        #expect(buffer.popLast() == a)
        #expect(buffer.popLast() == nil)
    }

    @Test func evictsOldestEntriesOnceOverBudget() {
        var buffer = LibretroRewindBuffer(maxBytes: 25)
        buffer.push(Data(repeating: 1, count: 10)) // total 10
        buffer.push(Data(repeating: 2, count: 10)) // total 20
        buffer.push(Data(repeating: 3, count: 10)) // total 30 -> evict oldest (1) -> 20
        #expect(buffer.count == 2)
        #expect(buffer.totalBytes == 20)
        // The oldest entry (the all-1s one) is gone; only 2 and 3 remain,
        // popped newest first.
        #expect(buffer.popLast() == Data(repeating: 3, count: 10))
        #expect(buffer.popLast() == Data(repeating: 2, count: 10))
        #expect(buffer.popLast() == nil)
    }

    @Test func neverEvictsBelowOneEntryEvenWhenOversized() {
        var buffer = LibretroRewindBuffer(maxBytes: 5)
        buffer.push(Data(repeating: 1, count: 50))
        #expect(buffer.count == 1)
        #expect(buffer.totalBytes == 50)
    }

    @Test func removeAllClearsEverything() {
        var buffer = LibretroRewindBuffer(maxBytes: 1_000)
        buffer.push(Data(repeating: 1, count: 10))
        buffer.removeAll()
        #expect(buffer.isEmpty)
        #expect(buffer.totalBytes == 0)
    }
}
