import Foundation
import Testing
@testable import romm

@MainActor
struct EmulatorCoreTeardownTests {
    @Test func doesNotBlockTheCallerWhileTheCoreHangs() async {
        let hang = DispatchSemaphore(value: 0)
        var timedOut = false
        let teardown = EmulatorCoreTeardown(timeout: 0.05) { timedOut = true }

        teardown.run { hang.wait() }

        // Reaching this line at all means `run` returned while the work hangs.
        await waitUntil { timedOut }
        #expect(timedOut)
        hang.signal()
    }

    @Test func finishesOnTheMainThreadWithoutTimingOut() async {
        var timedOut = false
        var finishedOnMain = false
        let teardown = EmulatorCoreTeardown(timeout: 0.05) { timedOut = true }

        teardown.run({}, then: { finishedOnMain = Thread.isMainThread })

        await waitUntil { finishedOnMain }
        try? await Task.sleep(nanoseconds: 100_000_000)
        #expect(finishedOnMain)
        #expect(!timedOut)
    }

    @Test func runsTheWorkBeforeTheCompletion() async {
        var order: [String] = []
        let lock = NSLock()
        let teardown = EmulatorCoreTeardown { }

        teardown.run({
            lock.withLock { order.append("work") }
        }, then: {
            lock.withLock { order.append("completion") }
        })

        await waitUntil { lock.withLock { order.count == 2 } }
        #expect(order == ["work", "completion"])
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<100 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}
