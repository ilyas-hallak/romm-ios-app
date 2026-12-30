import Foundation

/// One connection to a stream. A reconnect takes a new instance. The audio
/// session stays active after `stop`, whoever shows the stream gives it back.
nonisolated protocol PStreamPlayer: AnyObject, Sendable {
    var id: UUID { get }
    func start()
    func stop()
    func send(_ message: StreamPadMessage)
    /// Call once a second, every call starts a new window.
    func takeStatistics() -> StreamStatistics
}

nonisolated struct StreamPlayerEvent: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case connected
        case closed(StreamClosure)
    }

    /// An event can arrive after its connection was replaced, this tells them apart.
    let playerID: UUID
    let kind: Kind
}

nonisolated enum StreamClosure: Equatable, Sendable {
    /// This app closed it.
    case requested
    case connectionLost
    /// The token no longer opens the stream.
    case rejected
    /// On purpose, for example because another device took over.
    case endedByServer
    /// Connected, but nothing the app can show arrived.
    case noPicture
    case untrustedCertificate
    /// The system does not let the app into the local network, or still waits
    /// for the player's answer. Works again once that is a yes.
    case localNetworkDenied
    /// Refused by this app, only private addresses may go without encryption.
    case unencrypted

    /// Whether another try can work without anybody changing something.
    var isTemporary: Bool { self == .connectionLost }
}
