import Foundation
import Testing
@testable import romm

struct StreamFrameChainTests {
    private var chain = StreamFrameChain()

    private func frame(_ id: UInt16, after reference: UInt16? = nil, isKeyFrame: Bool = false) -> SelkiesVideoFrame {
        SelkiesVideoFrame(
            id: id, referenceId: reference ?? id, codec: .h264, isKeyFrame: isKeyFrame, width: 1, height: 1, payload: Data()
        )
    }

    private mutating func decode(_ frame: SelkiesVideoFrame) -> Bool {
        guard chain.canDecode(frame) else { return false }
        chain.append(frame.id)
        return true
    }

    @Test mutating func waitsForAKeyFrame() {
        #expect(!decode(frame(1)))
        #expect(decode(frame(2, isKeyFrame: true)))
        #expect(decode(frame(3, after: 2)))
    }

    @Test mutating func stopsWhenAFrameIsMissing() {
        #expect(decode(frame(1, isKeyFrame: true)))
        #expect(!decode(frame(3, after: 2)))
        #expect(!decode(frame(4, after: 1)))
        #expect(decode(frame(5, isKeyFrame: true)))
    }

    /// Decoding runs in the background, so the failure is only known later.
    @Test mutating func aFailureStopsTheFramesThatBuildOnIt() {
        #expect(decode(frame(1, isKeyFrame: true)))
        #expect(decode(frame(2, after: 1)))
        chain.restart()
        #expect(!decode(frame(3, after: 2)))
    }

    @Test mutating func aFailureFromBeforeTheKeyFrameNoLongerMatters() {
        #expect(decode(frame(1, isKeyFrame: true)))
        let failed = chain.link
        chain.restart()
        #expect(decode(frame(2, isKeyFrame: true)))
        #expect(chain.link != failed)
    }
}
