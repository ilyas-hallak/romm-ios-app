import Foundation

@MainActor
protocol PStreamingSessionRepository {
    /// Unavailable when the server is too old, has streaming off or does not
    /// allow it for this account. Throws only when it could not be asked.
    func availability() async throws -> StreamingAvailability
    /// Reserves a container and starts the game. Throws a `StreamingError` when
    /// the server declines.
    func claim(romId: Int, memoryCard: MemoryCardDecision?) async throws -> StreamingSession
    func status(of session: StreamingSession) async throws -> StreamingSessionStatus
    /// Has to be called about every 30 seconds. After 180 seconds without one
    /// the server hands the container to the next player. Returns false once
    /// the session is gone or no longer this account's.
    func heartbeat(_ session: StreamingSession) async throws -> Bool
    /// Ends the session. The server answers at once and saves on its own afterwards.
    func release(_ session: StreamingSession, saving: Bool) async throws
    /// Whether RomM itself answers, whatever the container does.
    func isServerReachable() async -> Bool
}
