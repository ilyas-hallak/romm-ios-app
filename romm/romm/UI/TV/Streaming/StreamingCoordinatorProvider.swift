import Foundation

/// Keeps the coordinator between two streams, so a session that could not be
/// given back is tried again. One account's leftovers mean nothing on another
/// server, where the same numbers belong to other games.
@MainActor
final class StreamingCoordinatorProvider {
    private let account: () -> String?
    private let make: () -> PStreamingSessionCoordinator
    private var known: (account: String?, coordinator: PStreamingSessionCoordinator)?

    init(account: @escaping () -> String?, make: @escaping () -> PStreamingSessionCoordinator) {
        self.account = account
        self.make = make
    }

    var current: PStreamingSessionCoordinator {
        let account = account()
        if let known, known.account == account { return known.coordinator }
        let coordinator = make()
        known = (account, coordinator)
        return coordinator
    }

    /// Call on log out. Accounts paired by code all have the same name, so
    /// `account` alone does not tell them apart.
    func reset() { known = nil }
}
