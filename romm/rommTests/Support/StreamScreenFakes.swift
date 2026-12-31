import Foundation
import Observation
import os
@testable import romm

@MainActor
@Observable
final class FakeStreamingSessionCoordinator: PStreamingSessionCoordinator {
    enum Call: Equatable {
        case start(romId: Int, memoryCard: MemoryCardDecision?)
        case continuePlaying(claimedAt: String)
        case replace(claimedAt: String, romId: Int)
        case end(saving: Bool)
        case leaveRunning
    }

    var state = StreamingSessionState.idle
    @ObservationIgnored private(set) var calls: [Call] = []
    /// How many of the next calls that start something are turned down.
    @ObservationIgnored var refusals = 0
    /// `end` does not return for as long as this is set.
    @ObservationIgnored var holdsEnd = false
    @ObservationIgnored var stateAfterEnd = StreamingSessionState.ended(byServer: false, reason: nil)

    func start(romId: Int, memoryCard: MemoryCardDecision?) -> Bool {
        begin(.start(romId: romId, memoryCard: memoryCard), .reserving)
    }

    func continuePlaying(_ running: RunningStream) -> Bool {
        begin(.continuePlaying(claimedAt: running.session.claimedAt), .launching(isUnpacking: false))
    }

    func replace(_ running: RunningStream, withRomId romId: Int) -> Bool {
        begin(.replace(claimedAt: running.session.claimedAt, romId: romId), .savingPreviousGame)
    }

    func end(saving: Bool) async {
        calls.append(.end(saving: saving))
        await Task.yield()
        while holdsEnd { try? await Task.sleep(for: .milliseconds(1)) }
        state = stateAfterEnd
    }

    func reasonForSilence() async -> StreamingError { .streamingServerUnreachable }

    func leaveRunning() {
        calls.append(.leaveRunning)
        state = .ended(byServer: false, reason: nil)
    }

    private func begin(_ call: Call, _ first: StreamingSessionState) -> Bool {
        calls.append(call)
        guard refusals == 0 else {
            refusals -= 1
            return false
        }
        state = first
        return true
    }
}

nonisolated final class FakeStreamPlayer: PStreamPlayer {
    let id = UUID()
    let quality: StreamQuality
    let frameRate: StreamFrameRate
    private let onEvent: @Sendable (StreamPlayerEvent) -> Void
    private let state = OSAllocatedUnfairLock(initialState: (isRunning: false, sent: [StreamPadMessage]()))

    init(quality: StreamQuality, frameRate: StreamFrameRate, onEvent: @escaping @Sendable (StreamPlayerEvent) -> Void) {
        self.quality = quality
        self.frameRate = frameRate
        self.onEvent = onEvent
    }

    var isRunning: Bool { state.withLock { $0.isRunning } }
    func start() { state.withLock { $0.isRunning = true } }
    func stop() { state.withLock { $0.isRunning = false } }
    func send(_ message: StreamPadMessage) { state.withLock { $0.sent.append(message) } }
    func takeStatistics() -> StreamStatistics { StreamStatistics() }
    func report(_ kind: StreamPlayerEvent.Kind) { onEvent(StreamPlayerEvent(playerID: id, kind: kind)) }
}

@MainActor
final class FakeTVStreamPad: PTVStreamPad {
    var onMenuRequested: (() -> Void)?
    var onMenuCommand: ((EmulatorMenuCommand) -> Void)?
    var connected: ConnectedPad? = ConnectedPad(layout: .playStation, hasStickClicks: true, hasTouchpad: true)
    var isNavigatingMenu = false
    private(set) var isConnected = false
    private(set) var isDetached = false
    private(set) var analogPresses = 0

    func reload() {}
    func connect(send: @escaping @Sendable (StreamPadMessage) -> Void) { isConnected = true }
    func disconnect() { isConnected = false }
    func pressAnalogButton() { analogPresses += 1 }
    func detach() { isDetached = true }
    func makeControlsHint() -> ControlsHint? { nil }
}

@MainActor
final class FakeStreamingPreferences: PStreamingPreferences {
    var isEnabled = true
    var quality = StreamQuality.standard
    var showsStatistics = false
    var keepsLogs = false
    var frameRates: [Int: StreamFrameRate] = [:]

    func frameRate(forRomId romId: Int) -> StreamFrameRate? { frameRates[romId] }
    func setFrameRate(_ frameRate: StreamFrameRate, forRomId romId: Int) { frameRates[romId] = frameRate }
}

@MainActor
final class FakeStreamAudioSession: PStreamAudioSession {
    private(set) var returns = 0
    func giveBack() async { returns += 1 }
}

@MainActor
final class FakeBackgroundTime: PBackgroundTime {
    var remaining = 30.0
    private(set) var isRunning = false
    func begin() { isRunning = true }
    func end() { isRunning = false }
}
