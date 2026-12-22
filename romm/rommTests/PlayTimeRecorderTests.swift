import Foundation
import Testing
@testable import romm

@MainActor
struct PlayTimeRecorderTests {
    /// A clock the test moves by hand.
    private final class Clock {
        private let startInstant = ContinuousClock.now
        private(set) var elapsed: Duration = .zero
        var systemDate = Date(timeIntervalSince1970: 1_000.7)
        var instant: ContinuousClock.Instant { startInstant.advanced(by: elapsed) }

        func advance(seconds: Int) {
            elapsed += .seconds(seconds)
            systemDate += TimeInterval(seconds)
        }
    }

    private let clock = Clock()
    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("PlayTimeRecorderTests-\(UUID().uuidString)", isDirectory: true)

    private func makeRecorder(
        store: PPlaySessionStore,
        checkpointInterval: Duration = .seconds(3600),
        onFinished: @escaping () -> Void = {}
    ) -> PlayTimeRecorder {
        PlayTimeRecorder(
            romId: 7,
            loginDate: Date(timeIntervalSince1970: 1),
            store: store,
            checkpointInterval: checkpointInterval,
            instant: { clock.instant },
            date: { clock.systemDate },
            onFinished: onFinished
        )
    }

    @Test func leavesOutPausesAndEndsWithTheLastMomentOfPlay() throws {
        let store = PlaySessionStore(rootDirectory: root)
        var finishedCalls = 0
        let recorder = makeRecorder(store: store) { finishedCalls += 1 }

        recorder.gameDidStart()
        clock.advance(seconds: 10)
        recorder.pause()
        clock.advance(seconds: 100)
        recorder.resume()
        clock.advance(seconds: 5)
        recorder.pause()
        clock.advance(seconds: 50)
        recorder.finish()

        let session = try #require(store.finishedSessions().first)
        #expect(store.finishedSessions().count == 1)
        #expect(session.romId == 7)
        #expect(session.durationMs == 15_000)
        #expect(session.startTime == Date(timeIntervalSince1970: 1_000))
        #expect(abs(session.endTime.timeIntervalSince1970 - 1_115.7) < 0.001)
        #expect(finishedCalls == 1)
    }

    /// A pause right after another one happens on every trip to the background
    /// (inactive, then background) and with the menu open.
    @Test func repeatedCallsDoNotCountTwice() throws {
        let store = PlaySessionStore(rootDirectory: root)
        let recorder = makeRecorder(store: store)

        recorder.gameDidStart()
        recorder.resume()
        clock.advance(seconds: 10)
        recorder.pause()
        clock.advance(seconds: 10)
        recorder.pause()
        recorder.finish()
        recorder.finish()

        #expect(store.finishedSessions().map(\.durationMs) == [10_000])
    }

    @Test func aGameThatStartsWhilePausedCountsFromTheResume() throws {
        let store = PlaySessionStore(rootDirectory: root)
        let recorder = makeRecorder(store: store)

        recorder.pause()
        recorder.gameDidStart()
        clock.advance(seconds: 30)
        recorder.resume()
        clock.advance(seconds: 4)
        recorder.finish()

        let session = try #require(store.finishedSessions().first)
        #expect(session.durationMs == 4_000)
        #expect(session.startTime == Date(timeIntervalSince1970: 1_030))
    }

    @Test func aGameThatNeverRanLeavesNothing() {
        let store = PlaySessionStore(rootDirectory: root)
        var finishedCalls = 0
        let recorder = makeRecorder(store: store) { finishedCalls += 1 }

        clock.advance(seconds: 30)
        recorder.finish()

        #expect(store.finishedSessions().isEmpty)
        #expect(finishedCalls == 0)
    }

    @Test func turningTheSystemClockBackKeepsTheEndAfterTheStart() throws {
        let store = PlaySessionStore(rootDirectory: root)
        let recorder = makeRecorder(store: store)

        recorder.gameDidStart()
        clock.advance(seconds: 20)
        clock.systemDate -= 3_600
        recorder.finish()

        let session = try #require(store.finishedSessions().first)
        #expect(session.durationMs == 20_000)
        #expect(session.endTime > session.startTime)
    }

    @Test func aKilledAppKeepsTheTimeUpToTheLastPause() {
        let store = PlaySessionStore(rootDirectory: root)
        let recorder = makeRecorder(store: store)
        recorder.gameDidStart()
        clock.advance(seconds: 12)
        recorder.pause()

        #expect(store.finishedSessions().isEmpty, "Still running, must not be sent yet")
        let nextLaunch = PlaySessionStore(rootDirectory: root)
        #expect(nextLaunch.finishedSessions().map(\.durationMs) == [12_000])
    }

    @Test func aCrashKeepsTheTimeUpToTheLastCheckpoint() async {
        let store = PlaySessionStore(rootDirectory: root)
        let recorder = makeRecorder(store: store, checkpointInterval: .milliseconds(5))
        recorder.gameDidStart()
        clock.advance(seconds: 60)

        let file = root.appendingPathComponent(PlaySessionStore.fileName)
        let deadline = Date().addingTimeInterval(5)
        while !FileManager.default.fileExists(atPath: file.path), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }

        #expect(PlaySessionStore(rootDirectory: root).finishedSessions().map(\.durationMs) == [60_000])
        recorder.finish()
    }
}
