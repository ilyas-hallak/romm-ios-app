import Foundation

@MainActor
protocol PGetStreamingAvailabilityUseCase {
    func execute() async -> StreamingAvailability
}

/// Asks once per account and app start, every game page wants to know.
@MainActor
final class GetStreamingAvailabilityUseCase: PGetStreamingAvailabilityUseCase {
    private let repository: PStreamingSessionRepository
    /// Changes with the server and the signed-in user.
    private let account: () -> String?
    private var known: (account: String?, availability: StreamingAvailability)?
    private var running: (account: String?, request: Task<StreamingAvailability?, Never>)?

    init(repository: PStreamingSessionRepository, account: @escaping () -> String?) {
        self.repository = repository
        self.account = account
    }

    /// A server that did not answer counts as unavailable until the next call.
    func execute() async -> StreamingAvailability {
        let account = account()
        if let known, known.account == account { return known.availability }

        let request = running.flatMap { $0.account == account ? $0.request : nil }
            ?? Task { [repository] in try? await repository.availability() }
        running = (account, request)
        let answer = await request.value

        if running?.request == request { running = nil }
        if let answer, account == self.account() { known = (account, answer) }
        return answer ?? .unavailable
    }
}
