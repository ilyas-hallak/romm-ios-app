import Foundation

/// Keeps the local data of several servers apart.
nonisolated protocol PServerDataScope: Sendable {
    var currentServerId: String? { get }
    func key(for romId: Int) -> ServerDataKey
    func visibleId(storedId: Int, serverId: String?) -> Int?
    /// False while it is not known that a save belongs to the signed in server.
    func canSync(romId: Int) -> Bool
    /// Throws when the data a caller works with is no longer the signed in server's.
    func checkServer() throws
}

extension PServerDataScope {
    func checkServer() throws {}
}

/// Holds on to the server that is signed in when a sync starts. Signing in
/// elsewhere ends that sync: its ids mean other games on the next server.
nonisolated struct SyncServerScope: PServerDataScope {
    struct ServerChangedError: LocalizedError {
        var errorDescription: String? {
            String(localized: "Sync stopped because another server was signed in to.")
        }
    }

    private let serverData: PServerDataScope
    private let serverId: String?

    init(_ serverData: PServerDataScope) {
        self.serverData = serverData
        self.serverId = serverData.currentServerId
    }

    var currentServerId: String? { serverData.currentServerId }
    func key(for romId: Int) -> ServerDataKey { serverData.key(for: romId) }
    func visibleId(storedId: Int, serverId: String?) -> Int? {
        serverData.visibleId(storedId: storedId, serverId: serverId)
    }
    func canSync(romId: Int) -> Bool {
        currentServerId == serverId && serverData.canSync(romId: romId)
    }
    func checkServer() throws {
        guard currentServerId == serverId else { throw ServerChangedError() }
    }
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
    /// Files a device id the signed in server has just answered for.
    func recordDevice(id: String)
    /// Drops a device id the signed in server does not know.
    func dropDevice(id: String)

    /// Stored ids of legacy data without an owner.
    func unassignedIds() -> [Int]
    /// - Returns: false when this server already has its own data for the id.
    @discardableResult
    func assign(storedId: Int) -> Bool
    func reject(storedId: Int)
}
