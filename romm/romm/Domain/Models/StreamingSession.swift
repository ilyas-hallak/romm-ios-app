import Foundation

/// A claimed streaming container.
nonisolated struct StreamingSession: Equatable, Sendable {
    let platform: String
    /// Nil for a session this app did not start itself, the server does not
    /// tell it then.
    let container: String?
    /// Names exactly this claim, so a late request never ends one that replaced it.
    let claimedAt: String
}

/// A session of the same player that is still running, from this app or another.
nonisolated struct RunningStream: Equatable, Sendable {
    let session: StreamingSession
    let romName: String?
}

nonisolated enum StreamingSessionStatus: Equatable, Sendable {
    /// The container is reserved, the emulator is still starting. Unpacking a
    /// large game first can take minutes.
    case launching(isUnpacking: Bool)
    case ready(StreamRoom)
    /// `reason` is only set when an admin ended the session and gave one.
    case ended(reason: String?)
}

/// Where a stream is served, and what opens it.
nonisolated struct StreamRoom: Equatable, Sendable {
    let address: URL
    let token: StreamToken?
}

/// Lets its holder play and end the session, so it never prints itself.
nonisolated struct StreamToken: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let value: String

    var description: String { "<hidden>" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}

/// The answer to a memory card the server found in the container.
nonisolated enum MemoryCardDecision: Sendable {
    case keep
    case startFresh
}

nonisolated struct FoundMemoryCard: Equatable, Sendable {
    let fileCount: Int
    let totalBytes: Int
    let gameCodes: [String]
}
