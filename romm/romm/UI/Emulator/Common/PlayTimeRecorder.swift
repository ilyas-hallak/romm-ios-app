import Foundation

/// Follows one running game and writes its play time to the store. Both
/// emulator sessions report to it, it knows nothing about either core.
@MainActor
final class PlayTimeRecorder {
    private let romId: Int
    private let loginDate: Date
    private let store: PPlaySessionStore
    private let onFinished: () -> Void
    private let checkpointInterval: Duration
    private let instant: () -> ContinuousClock.Instant
    private let date: () -> Date

    private let sessionId = UUID()
    private var meter = PlayTimeMeter()
    private var hasGameStarted = false
    private var isPaused = false
    private var isFinished = false
    private var checkpoints: Task<Void, Never>?

    /// - Parameter onFinished: Called once a session is ready to be sent.
    init(
        romId: Int,
        loginDate: Date,
        store: PPlaySessionStore,
        checkpointInterval: Duration = .seconds(60),
        instant: @escaping () -> ContinuousClock.Instant = { .now },
        date: @escaping () -> Date = Date.init,
        onFinished: @escaping () -> Void
    ) {
        self.romId = romId
        self.loginDate = loginDate
        self.store = store
        self.checkpointInterval = checkpointInterval
        self.instant = instant
        self.date = date
        self.onFinished = onFinished
    }

    func gameDidStart() {
        hasGameStarted = true
        updateMeter()
    }

    /// Counts before the start too: the app can go to the background while the
    /// core is still loading.
    func pause() {
        isPaused = true
        updateMeter()
    }

    func resume() {
        isPaused = false
        updateMeter()
    }

    func finish() {
        guard !isFinished else { return }
        isFinished = true
        updateMeter()
        if save() { onFinished() }
    }

    // MARK: - Private

    private func updateMeter() {
        if hasGameStarted, !isPaused, !isFinished {
            meter.run(at: instant(), date: date())
            startCheckpoints()
        } else {
            meter.halt(at: instant())
            checkpoints?.cancel()
            checkpoints = nil
            // A pause is often the last thing that runs before iOS ends the app.
            if !isFinished { save() }
        }
    }

    /// Covers a crash in the middle of a game, where no pause comes first.
    private func startCheckpoints() {
        guard checkpoints == nil else { return }
        checkpoints = Task { [weak self, checkpointInterval] in
            while true {
                try? await Task.sleep(for: checkpointInterval)
                guard !Task.isCancelled, let self else { return }
                self.save()
            }
        }
    }

    @discardableResult
    private func save() -> Bool {
        guard let reading = meter.reading(at: instant()) else { return false }
        store.save(PlaySession(
            id: sessionId,
            romId: romId,
            loginDate: loginDate,
            startTime: reading.startTime,
            endTime: reading.endTime,
            durationMs: reading.durationMs,
            isFinished: isFinished
        ))
        return true
    }
}
