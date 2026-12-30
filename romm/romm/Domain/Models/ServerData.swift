import Foundation

/// Where the local data of a game is filed. ROM ids are only unique per
/// server, so everything stored by id has to carry the server as well.
nonisolated struct ServerDataKey: Equatable, Sendable {
    /// `nil` for data from before saves were kept per server.
    let serverId: String?
    let romId: Int

    var path: String { serverId.map { "\($0)/\(romId)" } ?? "\(romId)" }
    /// The same key for places that hold files next to each other.
    var fileNamePrefix: String { serverId.map { "\($0)-\(romId)" } ?? "\(romId)" }
}

/// A server this app has been signed in to.
nonisolated struct KnownServer: Codable, Equatable, Sendable {
    let id: String
    var urls: [String]
    var deviceId: String?
    /// Set once this server itself has answered for `deviceId`. An id found
    /// on the device may come from a server the app was signed in to earlier.
    var isDeviceConfirmed: Bool?
}

/// Records which server the games and saves on this device belong to.
///
/// Data from before this record existed stays where it is and is listed in
/// `legacy`. No file is ever moved, so there is no half finished state to
/// recover from.
nonisolated struct ServerDataIndex: Codable, Equatable, Sendable {
    struct LegacyEntry: Codable, Equatable, Sendable {
        /// The server this data was matched or assigned to.
        var owner: String?
        /// Servers that have a different game under this id.
        var rejectedBy: Set<String> = []
    }

    var servers: [KnownServer] = []
    var currentServerId: String?
    /// The first server seen, most likely where the legacy data comes from.
    var originalServerId: String?
    var legacy: [Int: LegacyEntry] = [:]
}

/// Answers how local data looks from the server that is signed in.
nonisolated struct ServerDataView: Equatable, Sendable {
    enum LegacyPlacement: Equatable {
        /// Listed under its own id.
        case shown
        /// Listed under the negated id: playable, but not this server's game.
        case detached
        /// Belongs to another server.
        case hidden
    }

    var index: ServerDataIndex
    var currentServerId: String?
    /// Fixed when a server is activated, so a game never changes its id while
    /// it is being played.
    var detachedIds: Set<Int> = []

    func placement(ofLegacy romId: Int) -> LegacyPlacement {
        guard let currentServerId else { return .shown }
        guard let owner = index.legacy[romId]?.owner else {
            let isOriginal = currentServerId == index.originalServerId
            return isOriginal && !detachedIds.contains(romId) ? .shown : .detached
        }
        return owner == currentServerId ? .shown : .hidden
    }

    /// The id the app uses for a stored game, `nil` when it is not shown.
    func visibleId(storedId: Int, serverId: String?) -> Int? {
        if let serverId { return serverId == currentServerId ? storedId : nil }
        switch placement(ofLegacy: storedId) {
        case .shown: return storedId
        case .detached: return -storedId
        case .hidden: return nil
        }
    }

    func key(for romId: Int) -> ServerDataKey {
        if romId < 0 { return ServerDataKey(serverId: nil, romId: -romId) }
        let isLegacy = index.legacy[romId] != nil && placement(ofLegacy: romId) == .shown
        return ServerDataKey(serverId: isLegacy ? nil : currentServerId, romId: romId)
    }

    func canSync(romId: Int) -> Bool {
        guard romId > 0, let currentServerId else { return false }
        guard let entry = index.legacy[romId], placement(ofLegacy: romId) == .shown else { return true }
        return entry.owner == currentServerId
    }

    /// Ids of legacy data no server has been found for, as stored on disk.
    var unassignedIds: [Int] {
        index.legacy.filter { $0.value.owner == nil }.keys.sorted()
    }
}
