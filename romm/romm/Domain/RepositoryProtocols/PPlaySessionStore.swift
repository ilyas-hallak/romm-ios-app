import Foundation

/// The play sessions the server does not have yet, kept across launches.
nonisolated protocol PPlaySessionStore {
    /// Adds the session, or replaces the one with the same id.
    func save(_ session: PlaySession)
    /// Oldest first, without the game that is still running.
    func finishedSessions(of account: PlaySessionAccount) -> [PlaySession]
    func remove(ids: Set<UUID>)

    /// The account behind a sign-in, once the server has told us.
    func account(forLogin loginDate: Date) -> PlaySessionAccount?
    func setAccount(_ account: PlaySessionAccount, forLogin loginDate: Date)
}
