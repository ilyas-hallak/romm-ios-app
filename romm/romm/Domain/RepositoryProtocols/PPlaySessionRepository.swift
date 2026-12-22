import Foundation

protocol PPlaySessionRepository {
    func isServerReachable() async -> Bool
    func currentUserId() async throws -> Int
    /// False only when the server says it does not know the device.
    func isDeviceKnown(id: String) async -> Bool
    /// One result per session, by position. Nil where the server gave none.
    func submit(_ sessions: [PlaySession], deviceId: String) async throws -> [PlaySessionSubmitResult?]
}
