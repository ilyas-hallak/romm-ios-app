import Foundation

@MainActor
protocol PGetStreamingAvailabilityUseCase {
    func execute() async -> StreamingAvailability
}

/// Asks once per account, server version and app start, every game page wants to know.
@MainActor
final class GetStreamingAvailabilityUseCase: PGetStreamingAvailabilityUseCase {
    private struct Key: Equatable {
        let account: String?
        let serverVersion: String?
    }

    private let repository: PStreamingSessionRepository
    private let heartbeatRepository: PHeartbeatRepository
    /// Changes with the server and the signed-in user.
    private let account: () -> String?
    private var known: (key: Key, availability: StreamingAvailability)?
    private var running: (key: Key, request: Task<StreamingAvailability?, Never>)?

    private var key: Key {
        Key(account: account(), serverVersion: heartbeatRepository.getLastKnownServerVersion())
    }

    init(
        repository: PStreamingSessionRepository,
        heartbeatRepository: PHeartbeatRepository,
        account: @escaping () -> String?
    ) {
        self.repository = repository
        self.heartbeatRepository = heartbeatRepository
        self.account = account
    }

    /// A server that did not answer counts as unavailable until the next call.
    func execute() async -> StreamingAvailability {
        let key = key
        if let known, known.key == key { return known.availability }

        let request = running.flatMap { $0.key == key ? $0.request : nil }
            ?? Task { [repository] in try? await repository.availability() }
        running = (key, request)
        let answer = await request.value

        if running?.request == request { running = nil }
        if let answer, key == self.key { known = (key, answer) }
        return answer ?? .unavailable
    }
}
