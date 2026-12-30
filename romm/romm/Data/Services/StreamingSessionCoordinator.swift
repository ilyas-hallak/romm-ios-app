import Foundation
import Observation

/// Owns the claimed session. Nothing else may release it or keep it alive, so
/// no way out can forget the server, which has only one seat.
@MainActor
@Observable
final class StreamingSessionCoordinator: PStreamingSessionCoordinator {
    private static let heartbeatInterval = Duration.seconds(30)
    private static let launchPollInterval = Duration.seconds(1)
    /// Without those that report unpacking, which takes as long as it takes.
    private static let maximumLaunchPolls = 600
    private static let savingPollInterval = Duration.seconds(3)
    private static let maximumSavingPolls = 20
    /// About a minute offline, where every poll fails at once.
    private static let missedPollPauses: [Duration] = [1, 2, 4, 8, 15, 15, 15].map { .seconds($0) }
    /// The holder can change while the server answers, so one refusal right
    /// after a release says little.
    private static let busyPollsAfterRelease = 2
    private static let claimRetries: [Duration] = [.seconds(2), .seconds(5)]
    private static let releaseRetries: [Duration] = [.seconds(1), .seconds(3)]
    /// How long the player waits without a sign of the container. Reserving took
    /// 2.2 seconds at most when measured, but the server itself may wait 20 for
    /// the saves of the game before.
    private static let signLimit = Duration.seconds(30)
    /// The server asks the container before it tells the status of a launch, and
    /// gives up after 5 seconds. A quicker answer means the container is there.
    private static let silentAnswer = Duration.seconds(4)
    /// The server itself is gone. Long enough for it to restart.
    private static let offlineLimit = Duration.seconds(60)

    private struct Unreleased {
        let session: StreamingSession
        let saving: Bool
        /// From the run that `state` tells about, so `end` still decides about saving.
        var isCurrent: Bool
    }

    private(set) var state = StreamingSessionState.idle

    @ObservationIgnored private let repository: PStreamingSessionRepository
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private let waitForLimit: @Sendable (Duration) async throws -> Void
    @ObservationIgnored private let now: @Sendable () -> SuspendingClock.Instant
    @ObservationIgnored private var session: StreamingSession?
    /// Could not be given back yet, the next `end` or start tries again.
    @ObservationIgnored private var unreleased: [Unreleased] = []
    /// False while a running game is only being opened. It may run fine on
    /// another device, so failing to open it here must not end it there.
    @ObservationIgnored private var ownsSession = false
    /// A claim without a clear answer. The server may have reserved for it,
    /// although there is no `session`.
    @ObservationIgnored private var openClaim: (romId: Int, memoryCard: MemoryCardDecision?)?
    @ObservationIgnored private var work: Task<Void, Never>?
    /// Still running after a failure, the next start waits for it.
    @ObservationIgnored private var pendingRelease: Task<Bool, Never>?
    @ObservationIgnored private var ending: Task<Void, Never>?
    /// The claims given back lately. For a moment the server still reports them.
    @ObservationIgnored private var released: Set<String> = []

    init(
        repository: PStreamingSessionRepository,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        waitForLimit: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0, clock: .suspending) },
        now: @escaping @Sendable () -> SuspendingClock.Instant = { SuspendingClock().now }
    ) {
        self.repository = repository
        self.sleep = sleep
        self.waitForLimit = waitForLimit
        self.now = now
    }

    @discardableResult
    func start(romId: Int, memoryCard: MemoryCardDecision?) -> Bool {
        begin(.reserving) { coordinator in
            try await coordinator.claimAndPlay(romId: romId, memoryCard: memoryCard)
        }
    }

    @discardableResult
    func continuePlaying(_ running: RunningStream) -> Bool {
        guard canBegin else { return false }
        // Before the first step, `end` can come earlier than that.
        session = running.session
        // One that was started here and could not be given back is still ours.
        ownsSession = unreleased.contains { $0.session.claimedAt == running.session.claimedAt }
        openClaim = nil
        unreleased.removeAll { $0.session.claimedAt == running.session.claimedAt }
        return begin(.launching(isUnpacking: false)) { coordinator in
            try await coordinator.play(running.session, isNew: false)
        }
    }

    @discardableResult
    func replace(_ running: RunningStream, withRomId romId: Int) -> Bool {
        guard canBegin else { return false }
        openClaim = nil
        unreleased.removeAll { $0.session.claimedAt == running.session.claimedAt }
        unreleased.append(Unreleased(session: running.session, saving: true, isCurrent: false))
        return begin(.savingPreviousGame) { coordinator in
            guard await coordinator.release(running.session, saving: true, isCurrent: false).value else { throw StreamingError.unreachable }
            try await coordinator.claimAndPlay(romId: romId, memoryCard: nil)
        }
    }

    func end(saving: Bool) async {
        switch state {
        case .idle: return
        case .releasing: await ending?.value
        case .ended, .failed:
            _ = await pendingRelease?.value
            // Another call may have gone on meanwhile.
            if case .releasing = state { return await end(saving: saving) }
            guard canBegin, !unreleased.isEmpty || openClaim != nil else { return }
            await giveBack(saving: saving)
        case .reserving, .savingPreviousGame, .launching, .ready: await giveBack(saving: saving)
        }
    }

    func leaveRunning() {
        switch state {
        case .launching, .ready: break
        case .idle, .reserving, .savingPreviousGame, .releasing, .ended, .failed: return
        }
        work?.cancel()
        session = nil
        state = .ended(byServer: false, reason: nil)
    }

    private func giveBack(saving: Bool) async {
        state = .releasing
        work?.cancel()
        let task = Task {
            // A claim on its way is waited for, the server may have reserved already.
            await work?.value
            _ = await pendingRelease?.value
            let running = await findLostSession()
            await releaseLeftovers(saving: saving)
            var isReleased = unreleased.isEmpty && openClaim == nil
            if let session = takeSession() {
                // Only a game started here may be thrown away.
                isReleased = await release(session, saving: saving || !ownsSession, isCurrent: ownsSession).value && isReleased
            }
            state = if let running, !released.contains(running.session.claimedAt) { .failed(.alreadyPlaying(running)) }
                else if isReleased { .ended(byServer: false, reason: nil) }
                else { .failed(.notReleased) }
            ending = nil
        }
        ending = task
        await task.value
    }

    /// Asks for the session of a claim without a clear answer. Returns a running
    /// game that can be it or an older one, which only the player can tell.
    private func findLostSession() async -> RunningStream? {
        guard let openClaim else { return nil }
        do {
            // Without the old answer about the memory card, it may be another one by now.
            session = try await claimInTime(romId: openClaim.romId, memoryCard: nil)
            ownsSession = true
        } catch StreamingError.alreadyPlaying(let running) {
            self.openClaim = nil
            return running
        } catch {
            // Still unknown, or `claim` found that nothing is reserved.
        }
        return nil
    }

    private func releaseLeftovers(saving: Bool) async {
        for leftover in unreleased {
            let saving = leftover.isCurrent ? saving : leftover.saving
            _ = await release(leftover.session, saving: saving, isCurrent: leftover.isCurrent).value
        }
    }

    // MARK: - Flow

    private func begin(
        _ first: StreamingSessionState,
        _ steps: @escaping @MainActor (StreamingSessionCoordinator) async throws -> Void
    ) -> Bool {
        guard canBegin else { return false }
        state = first
        work = Task {
            do {
                if let pendingRelease {
                    guard await inTime({ await pendingRelease.value }) != nil else { throw await reasonForSilence() }
                    self.pendingRelease = nil
                }
                for index in unreleased.indices { unreleased[index].isCurrent = false }
                try Task.checkCancellation()
                try await steps(self)
            } catch {
                // Cancelled only by `end`, which goes on from here.
                if !Task.isCancelled { fail(error) }
            }
        }
        return true
    }

    private var canBegin: Bool {
        switch state {
        case .idle, .ended, .failed: true
        case .reserving, .savingPreviousGame, .launching, .ready, .releasing: false
        }
    }

    private func claimAndPlay(romId: Int, memoryCard: MemoryCardDecision?) async throws {
        await releaseLeftovers(saving: true)
        // One for another game can sit in another container.
        if let lostClaim = openClaim, lostClaim.romId != romId {
            if let running = await findLostSession(), !released.contains(running.session.claimedAt) {
                // Cut short, `end` has to find it again.
                if Task.isCancelled { openClaim = lostClaim }
                throw StreamingError.alreadyPlaying(running)
            }
            if let lost = takeSession() { _ = await release(lost, saving: true, isCurrent: false).value }
            // Going on would forget a game that may hold a container.
            guard openClaim == nil else { throw StreamingError.unreachable }
        }
        try Task.checkCancellation()
        let session = try await claimWhenFree(romId: romId, memoryCard: memoryCard)
        self.session = session
        ownsSession = true
        released = []
        try Task.checkCancellation()
        state = .launching(isUnpacking: false)
        try await play(session, isNew: true)
    }

    private func play(_ session: StreamingSession, isNew: Bool) async throws {
        try Task.checkCancellation()
        guard let room = try await waitUntilReady(session, isNew: isNew) else { return }
        try Task.checkCancellation()
        ownsSession = true
        state = .ready(room)
        try await keepAlive(session)
    }

    private func claimWhenFree(romId: Int, memoryCard: MemoryCardDecision?) async throws -> StreamingSession {
        var memoryCard = memoryCard
        var busyPolls = released.isEmpty ? 0 : Self.busyPollsAfterRelease
        for _ in 0..<Self.maximumSavingPolls {
            try Task.checkCancellation()
            do {
                return try await claimInTime(romId: romId, memoryCard: memoryCard)
            } catch StreamingError.savingPreviousGame {
            } catch StreamingError.alreadyPlaying(let running) where released.contains(running.session.claimedAt) {
            } catch StreamingError.busy where busyPolls > 0 {
                busyPolls -= 1
            }
            try Task.checkCancellation()
            // The game before can leave another card than the one the player decided about.
            memoryCard = nil
            state = .savingPreviousGame
            try await sleep(Self.savingPollInterval)
        }
        throw StreamingError.savingPreviousGame
    }

    /// The server answers a claim once it reached the container, which takes
    /// minutes when that one is gone. The claim goes on then, and what it still
    /// reserves is given back. The next start waits for that.
    private func claimInTime(romId: Int, memoryCard: MemoryCardDecision?) async throws -> StreamingSession {
        let claim = Task { try await self.claim(romId: romId, memoryCard: memoryCard) }
        let result = await withTaskCancellationHandler {
            await inTime { await claim.result }
        } onCancel: {
            claim.cancel()
        }
        if let result { return try result.get() }
        // Only ends the retries, not a request on its way.
        claim.cancel()
        pendingRelease = Task {
            guard let session = try? await claim.value else { return false }
            return await release(session, saving: true, isCurrent: false).value
        }
        throw await reasonForSilence()
    }

    func reasonForSilence() async -> StreamingError {
        await repository.isServerReachable() ? .streamingServerUnreachable : .unreachable
    }

    /// Nil when it takes longer than the player should wait. It goes on then.
    private func inTime<Answer: Sendable>(_ answer: @escaping @MainActor () async -> Answer) async -> Answer? {
        let (answers, continuation) = AsyncStream.makeStream(of: Answer?.self)
        Task { continuation.yield(await answer()) }
        let limit = Task { [waitForLimit] in
            if (try? await waitForLimit(Self.signLimit)) != nil { continuation.yield(nil) }
        }
        defer { limit.cancel() }
        // A task of its own, because a cancelled one would not wait.
        return await Task { await answers.first { _ in true } ?? nil }.value
    }

    /// Without a clear answer the server may have reserved the container, asking
    /// again tells. What it calls the player's
    /// running game then can also be an older one, so that stays the player's choice.
    private func claim(romId: Int, memoryCard: MemoryCardDecision?) async throws -> StreamingSession {
        for pause in Self.claimRetries + [nil] {
            do {
                let session = try await uncancelledClaim(romId: romId, memoryCard: memoryCard)
                openClaim = nil
                return session
            } catch {
                if Self.leavesClaimOpen(error) { openClaim = (romId, memoryCard) }
                if openClaim?.romId == romId, Self.provesNothingIsReserved(error) { openClaim = nil }
                // Once cancelled, `end` asks instead.
                guard openClaim != nil, Self.isWorthAsking(after: error), let pause, !Task.isCancelled else { throw error }
                await Task { [sleep] in try? await sleep(pause) }.value
            }
        }
        throw StreamingError.unreachable
    }

    private func uncancelledClaim(romId: Int, memoryCard: MemoryCardDecision?) async throws -> StreamingSession {
        try await Task { [repository] in try await repository.claim(romId: romId, memoryCard: memoryCard) }.value
    }

    /// Nil when the server ended the session, which `state` tells then.
    private func waitUntilReady(_ session: StreamingSession, isNew: Bool) async throws -> StreamRoom? {
        var missedPolls = 0
        var polls = 0
        var silentSince: SuspendingClock.Instant?
        var offlineSince: SuspendingClock.Instant?
        while polls < Self.maximumLaunchPolls {
            let asked = now()
            do {
                let status = try await repository.status(of: session)
                try Task.checkCancellation()
                missedPolls = 0
                offlineSince = nil
                switch status {
                case .ready(let room): return room
                case .launching(let isUnpacking):
                    state = .launching(isUnpacking: isUnpacking)
                    if !isUnpacking { polls += 1 }
                    if isUnpacking || now() - asked < Self.silentAnswer {
                        silentSince = nil
                    } else {
                        let start = silentSince ?? asked
                        guard now() - start < Self.signLimit else { throw StreamingError.streamingServerUnreachable }
                        silentSince = start
                    }
                case .ended(let reason?):
                    endedByServer(reason: reason)
                    return nil
                case .ended(nil):
                    guard isNew else {
                        endedByServer(reason: nil)
                        return nil
                    }
                    self.session = nil
                    throw StreamingError.launchFailed
                }
            } catch let error where Self.isPassing(error) {
                // Says nothing about the container.
                silentSince = nil
                let start = offlineSince ?? asked
                offlineSince = start
                guard missedPolls < Self.missedPollPauses.count, now() - start < Self.offlineLimit else {
                    throw StreamingError.unreachable
                }
                try await sleep(Self.missedPollPauses[missedPolls])
                missedPolls += 1
                continue
            }
            try await sleep(Self.launchPollInterval)
        }
        throw StreamingError.launchTimedOut
    }

    /// Starts with the running stream, until then the server keeps the claim itself.
    private func keepAlive(_ session: StreamingSession) async throws {
        while true {
            // A missed beat is made up for by the next one, the server waits
            // for several.
            let isAlive = (try? await repository.heartbeat(session)) ?? true
            try Task.checkCancellation()
            if !isAlive, case .ended(let reason) = try await statusAfterRefusedHeartbeat(of: session) {
                return endedByServer(reason: reason)
            }
            try await sleep(Self.heartbeatInterval)
        }
    }

    /// A proxy can refuse a heartbeat too, so the status decides. Nil when the
    /// server could not be asked right now.
    private func statusAfterRefusedHeartbeat(of session: StreamingSession) async throws -> StreamingSessionStatus? {
        do {
            let status = try await repository.status(of: session)
            try Task.checkCancellation()
            return status
        } catch let error where Self.isPassing(error) {
            return nil
        }
    }

    // MARK: - Ways out

    private func endedByServer(reason: String?) {
        session = nil
        state = .ended(byServer: true, reason: reason)
    }

    private func fail(_ error: Error) {
        if case APIClientError.invalidResponse(404, _) = error { return endedByServer(reason: nil) }
        let error = Self.streamingError(for: error)
        state = .failed(error)
        if case .alreadyPlaying = error { openClaim = nil }
        guard let session = takeSession(), ownsSession else { return }
        // The player did not choose to leave, so the game is saved.
        let release = release(session, saving: true, isCurrent: true)
        // A late claim may still be on its way.
        pendingRelease = Task { [pendingRelease] in
            _ = await pendingRelease?.value
            return await release.value
        }
    }

    private func takeSession() -> StreamingSession? {
        defer { session = nil }
        return session
    }

    private static func streamingError(for error: Error) -> StreamingError {
        switch error {
        case let error as StreamingError: error
        case APIClientError.authenticationRequired, APIClientError.invalidResponse(401, _),
             APIClientError.invalidResponse(403, _): .notAllowed
        default: .unreachable
        }
    }

    /// The only place that gives a session back. A task of its own, because the
    /// one that failed or was cancelled could no longer send anything.
    private func release(_ session: StreamingSession, saving: Bool, isCurrent: Bool) -> Task<Bool, Never> {
        Task {
            unreleased.removeAll { $0.session.claimedAt == session.claimedAt }
            for pause in Self.releaseRetries + [nil] {
                do {
                    try await repository.release(session, saving: saving)
                    released.insert(session.claimedAt)
                    return true
                } catch {
                    // A clear refusal would come every time.
                    guard Self.isPassing(error) || Self.needsSignIn(error) else { return false }
                    guard let pause, !Self.needsSignIn(error) else { break }
                    try? await sleep(pause)
                }
            }
            unreleased.append(Unreleased(session: session, saving: saving, isCurrent: isCurrent))
            return false
        }
    }

    /// The request went out, but what the server made of it is unknown.
    private static func leavesClaimOpen(_ error: Error) -> Bool {
        switch error {
        case APIClientError.networkError(let error as URLError):
            [.timedOut, .networkConnectionLost, .badServerResponse].contains(error.code)
        case APIClientError.decodingError, is DecodingError, StreamingError.unreachable: true
        default: false
        }
    }

    private static func isWorthAsking(after error: Error) -> Bool {
        isPassing(error) || leavesClaimOpen(error)
    }

    private static func needsSignIn(_ error: Error) -> Bool {
        switch error {
        case APIClientError.authenticationRequired, APIClientError.noCredentials, APIClientError.noConfiguration: true
        default: false
        }
    }

    private static func provesNothingIsReserved(_ error: Error) -> Bool {
        switch error {
        case StreamingError.notAllowed, StreamingError.notStreamable, StreamingError.memoryCardFound,
             StreamingError.savingPreviousGame, StreamingError.busy, StreamingError.launchFailed: true
        default: false
        }
    }

    /// Whether the same request can work a moment later.
    private static func isPassing(_ error: Error) -> Bool {
        switch error {
        case APIClientError.networkError, APIClientError.invalidResponse(500..., _),
             APIClientError.invalidResponse(408, _), APIClientError.invalidResponse(429, _),
             // A page of a proxy in place of the answer.
             APIClientError.decodingError, is DecodingError, APIClientError.cloudflareProtection,
             StreamingError.unreachable, StreamingError.holderUnknown,
             // The session is in the middle of a change.
             APIClientError.conflict: true
        default: false
        }
    }
}
