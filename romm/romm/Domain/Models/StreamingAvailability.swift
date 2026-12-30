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

    private let platforms: [String: Platform]

    /// The server passes slugs on the way its admin wrote them and ignores their case.
    init(platforms: [String: Platform]) {
        self.platforms = Dictionary(platforms.map { ($0.lowercased(), $1) }) { first, _ in first }
    }

    var platformSlugs: [String] { platforms.keys.sorted() }

    func platform(_ slug: String) -> Platform? { platforms[slug.lowercased()] }
}
