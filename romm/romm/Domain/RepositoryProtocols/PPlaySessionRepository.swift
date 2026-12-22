import Foundation

protocol PPlaySessionRepository {
    func isServerReachable() async -> Bool
    func currentUserId() async throws -> Int
    /// Throws when the server gave no clear answer.
    func isDeviceKnown(id: String) async throws -> Bool
    /// One result per session, by position. Nil where the server gave none.
    func submit(_ sessions: [PlaySession], deviceId: String) async throws -> [PlaySessionSubmitResult?]
}
