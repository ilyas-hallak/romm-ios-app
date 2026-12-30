import Foundation

/// What the server can stream for this account.
nonisolated struct StreamingAvailability: Equatable, Sendable {
    struct Platform: Equatable, Sendable {
        /// The server's id of the emulator, saves and states carry it too.
        let emulator: String
        let supportsMemoryCards: Bool
        let supportsLiveStates: Bool
    }

    static let unavailable = StreamingAvailability(platforms: [:])

    /// By platform slug.
    let platforms: [String: Platform]
}
