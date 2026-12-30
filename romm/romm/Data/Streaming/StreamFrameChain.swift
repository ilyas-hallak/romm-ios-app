import Foundation

/// Every frame builds on an earlier one, back to a key frame. This tells which
/// frames still have what they build on, the others would show garbage.
nonisolated struct StreamFrameChain {
    private static let rememberedFrames = 64

    private var isBroken = true
    /// Counts the key frames, to tell an old failure from one that still matters.
    /// Never starts over, a late failure would match again.
    private(set) var link = 0
    private var recentIds: [UInt16] = []

    mutating func canDecode(_ frame: SelkiesVideoFrame) -> Bool {
        if frame.isKeyFrame {
            isBroken = false
            link += 1
            recentIds = []
        } else if frame.referenceId != frame.id, !recentIds.contains(frame.referenceId) {
            // The server skipped a frame, or it got lost.
            isBroken = true
        }
        return !isBroken
    }

    mutating func append(_ id: UInt16) {
        recentIds.append(id)
        if recentIds.count > Self.rememberedFrames { recentIds.removeFirst() }
    }

    /// Waits for the next key frame.
    mutating func restart() {
        isBroken = true
        recentIds = []
    }
}
