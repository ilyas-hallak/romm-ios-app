import Foundation

@MainActor
protocol PGetStreamingAvailabilityUseCase {
    func execute() async -> StreamingAvailability
    /// Call on log out.
    func reset()
}

/// Remembers the answer for a while, every game page wants to know. Not for good:
/// an Apple TV keeps apps open for days, and the admin may add a platform.
@MainActor
final class GetStreamingAvailabilityUseCase: PGetStreamingAvailabilityUseCase {
    private struct Key: Equatable {
        let account: String?
        let serverVersion: String?
        let signIn: Int
    }

    private static let lifetime: TimeInterval = 5 * 60

    private let repository: PStreamingSessionRepository
    private let heartbeatRepository: PHeartbeatRepository
    /// Changes with the server and the signed-in user, but accounts paired by
    /// code all have the same name.
    private let account: () -> String?
    private let now: () -> Date
    private var signIn = 0
    private var known: (key: Key, availability: StreamingAvailability, date: Date)?
    private var running: (key: Key, request: Task<StreamingAvailability?, Never>)?

    private var key: Key {
        Key(account: account(), serverVersion: heartbeatRepository.getLastKnownServerVersion(), signIn: signIn)
    }

    init(
        repository: PStreamingSessionRepository,
        heartbeatRepository: PHeartbeatRepository,
        account: @escaping () -> String?,
        now: @escaping () -> Date = Date.init
    ) {
        self.repository = repository
        self.heartbeatRepository = heartbeatRepository
        self.account = account
        self.now = now
    }

    /// Without an answer the last one still counts, and the next call asks again.
    func execute() async -> StreamingAvailability {
        let key = key
        let last = known.flatMap { $0.key == key ? $0 : nil }
        if let last, now().timeIntervalSince(last.date) < Self.lifetime { return last.availability }

        let request = running.flatMap { $0.key == key ? $0.request : nil }
            ?? Task { [repository] in try? await repository.availability() }
        running = (key, request)
        let answer = await request.value

        if running?.request == request { running = nil }
        if let answer, key == self.key { known = (key, answer, now()) }
        return answer ?? last?.availability ?? .unavailable
    }

    func reset() { signIn += 1 }
}
