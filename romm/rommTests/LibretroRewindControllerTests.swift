import Foundation
import Testing
@testable import romm

@MainActor
struct LibretroRewindControllerTests {
    @Test func releaseSeenDuringStepHidesTheOverlay() {
        let (frontend, ticker, controller, progress) = makeController()
        captureFrames(on: frontend, count: 3)

        controller.setActive(true)
        // The core's input poll inside `stepOnce` is where a Select+L2
        // release usually lands on a real pad.
        frontend.onStepOnce = { controller.setActive(false) }
        ticker.tick?()

        #expect(controller.isActive == false)
        #expect(progress.last == .some(nil))
    }

    @Test func releaseBetweenStepsHidesTheOverlay() {
        let (frontend, ticker, controller, progress) = makeController()
        captureFrames(on: frontend, count: 3)

        controller.setActive(true)
        ticker.tick?()
        controller.setActive(false)

        #expect(progress.last == .some(nil))
        #expect(ticker.isInvalidated)
    }

    @Test func releaseAfterTheBufferRanOutHidesTheOverlay() {
        let (frontend, ticker, controller, progress) = makeController()
        captureFrames(on: frontend, count: 2)

        controller.setActive(true)
        for _ in 0..<5 { ticker.tick?() }
        #expect(progress.last??.bufferRemainingFraction == 0)

        controller.setActive(false)
        #expect(progress.last == .some(nil))
    }

    @Test func emptyBufferNeverShowsTheOverlay() {
        let (_, _, controller, progress) = makeController()
        var nothingToRewind = false
        controller.onNothingToRewind = { nothingToRewind = true }

        controller.setActive(true)
        controller.setActive(false)

        #expect(nothingToRewind)
        #expect(progress.events.isEmpty)
    }

    // MARK: - Helpers

    private func makeController() -> (FakeRewindFrontend, FakeRewindTicker, LibretroRewindController, ProgressLog) {
        let frontend = FakeRewindFrontend()
        let ticker = FakeRewindTicker()
        let controller = LibretroRewindController(frontend: frontend) { tick in
            ticker.tick = tick
            return ticker
        }
        let log = ProgressLog()
        controller.onProgress = { log.events.append($0) }
        return (frontend, ticker, controller, log)
    }

    /// Each capture needs `captureIntervalFrames` core frames, and the buffer
    /// only gets an entry from the second capture on.
    private func captureFrames(on frontend: FakeRewindFrontend, count: Int) {
        for _ in 0..<(count * LibretroRewindController.captureIntervalFrames) {
            frontend.onFrameDidRun?()
        }
    }
}

@MainActor
private final class ProgressLog {
    var events: [LibretroRewindController.RewindProgress?] = []
    var last: LibretroRewindController.RewindProgress?? { events.last }
}

@MainActor
private final class FakeRewindFrontend: PRewindFrontend {
    var onFrameDidRun: (() -> Void)?
    var onStepOnce: (() -> Void)?
    let currentFPS: Double = 60
    private var stateCounter: UInt8 = 0

    func saveStateData() -> Data? {
        stateCounter &+= 1
        return Data(repeating: stateCounter, count: 16)
    }

    func loadStateData(_ data: Data) -> Bool { true }
    func stepOnce() { onStepOnce?() }
    func flushAudio() {}
    func pause() {}
    func resume() {}
}

private final class FakeRewindTicker: PRewindTicker {
    var tick: (() -> Void)?
    private(set) var isInvalidated = false

    func start() {}
    func invalidate() { isInvalidated = true }
}
