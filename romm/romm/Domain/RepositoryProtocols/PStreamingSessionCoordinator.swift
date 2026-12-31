import Foundation

nonisolated enum StreamingSessionState: Equatable, Sendable {
    case idle
    case reserving
    /// The container still saves the game before this one.
    case savingPreviousGame
    case launching(isUnpacking: Bool)
    case ready(StreamRoom)
    case releasing
    /// Given back by this app, or ended by the server. `reason` is only set when
    /// an admin gave one.
    case ended(byServer: Bool, reason: String?)
    /// With `alreadyPlaying` and `memoryCardFound` the player has a choice, and
    /// the next call carries it out.
    case failed(StreamingError)
}

/// Takes one streaming session from reserving the server to giving it back.
/// Keeps a started one alive until `end` is called or the server ends it.
///
/// The calls that start something return false and do nothing while a session
/// is on its way, runs or is given back. Await `end` before starting another.
@MainActor
protocol PStreamingSessionCoordinator: AnyObject {
    var state: StreamingSessionState { get }
    @discardableResult
    func start(romId: Int, memoryCard: MemoryCardDecision?) -> Bool
    @discardableResult
    func continuePlaying(_ running: RunningStream) -> Bool
    /// Saves and ends `running`, then starts `romId`.
    @discardableResult
    func replace(_ running: RunningStream, withRomId romId: Int) -> Bool
    /// Gives the server back, whatever the session is doing. Returns once the
    /// server knows, it saves on its own afterwards. After `notReleased` it can
    /// be called again.
    func end(saving: Bool) async
    /// Lets go of a running game without ending it, because it goes on on
    /// another device or was never opened here.
    func leaveRunning()
    /// What to tell a player who waited too long: RomM is gone or only the
    /// container that streams.
    func reasonForSilence() async -> StreamingError
}
