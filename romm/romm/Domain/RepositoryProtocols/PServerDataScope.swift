import Foundation

/// Keeps the local data of several servers apart.
nonisolated protocol PServerDataScope: Sendable {
    var currentServerId: String? { get }
    func key(for romId: Int) -> ServerDataKey
    func visibleId(storedId: Int, serverId: String?) -> Int?
    /// False while it is not known that a save belongs to the signed in server.
    func canSync(romId: Int) -> Bool
}

/// Everything belongs to one server, for tests and previews.
nonisolated struct SingleServerDataScope: PServerDataScope {
    var currentServerId: String? { nil }
    func key(for romId: Int) -> ServerDataKey { ServerDataKey(serverId: nil, romId: romId) }
    func visibleId(storedId: Int, serverId: String?) -> Int? { storedId }
    func canSync(romId: Int) -> Bool { true }
}

/// The part that changes who owns what.
nonisolated protocol PServerDataRepository: PServerDataScope {
    /// Servers seen before, the latest one first.
    func knownServers() -> [KnownServer]
    func knownServer(matching urls: [String]) -> KnownServer?
    /// Makes a server the current one, a new one when `id` is `nil`.
    func activate(serverId id: String?, urls: [String])
    /// Applies rejections found since the last activation.
    func applyRejections()
    func recordDevice(id: String)

    /// Stored ids of legacy data without an owner.
    func unassignedIds() -> [Int]
    /// - Returns: false when this server already has its own data for the id.
    @discardableResult
    func assign(storedId: Int) -> Bool
    func reject(storedId: Int)
}
