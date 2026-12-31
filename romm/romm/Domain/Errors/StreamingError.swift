import Foundation

nonisolated enum StreamingError: LocalizedError, Equatable {
    case notAllowed
    /// No container serves the game's platform.
    case notStreamable
    case busy
    /// The previous game is still being saved, the container is free soon.
    case savingPreviousGame
    case alreadyPlaying(RunningStream)
    /// The container still holds a memory card, starting needs a decision about
    /// it. Nil when the server could not read it, then it cannot be kept.
    case memoryCardFound(FoundMemoryCard?)
    case launchFailed
    case launchTimedOut
    case invalidRoomAddress
    case unreachable
    /// RomM is there, but gets no answer from the container that streams.
    case streamingServerUnreachable
    /// Somebody plays, but the server did not get to tell whether it is this player.
    case holderUnknown
    /// The session could not be given back, so it runs out on the server.
    case notReleased

    var errorDescription: String? {
        switch self {
        case .notAllowed: "Your account is not allowed to stream. Ask the server's admin."
        case .notStreamable: "The server cannot stream this game."
        case .busy: "The server is streaming another game right now."
        case .savingPreviousGame: "The server is still saving the previous game."
        case .alreadyPlaying: "You already have a game running on the server."
        case .memoryCardFound: "The server found a memory card and needs to know what to do with it."
        case .launchFailed: "The server could not start this game."
        case .launchTimedOut: "The game did not start in time."
        case .invalidRoomAddress: "The server returned a stream address this app cannot open."
        case .unreachable: "The server did not answer."
        case .streamingServerUnreachable:
            "RomM gets no answer from the streaming server. Check that it is running and that its address in RomM is right."
        case .holderUnknown: "The server is busy, but could not tell with which game."
        case .notReleased:
            "The server did not answer. It saves the game and ends it by itself in a few minutes."
        }
    }
}
