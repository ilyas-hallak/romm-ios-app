import Foundation

/// Where the saves of a game are filed. ROM ids are only unique per server and
/// saves are personal, so everything stored by id carries the account as well.
nonisolated struct ServerDataKey: Equatable, Sendable {
    /// `nil` for data from before saves were kept apart.
    let accountId: String?
    let romId: Int

    var path: String { accountId.map { "\($0)/\(romId)" } ?? "\(romId)" }
    /// The same key for places that hold files next to each other.
    var fileNamePrefix: String { accountId.map { "\($0)-\(romId)" } ?? "\(romId)" }
}

/// One user of a server. The id names the folder their saves are in.
nonisolated struct KnownAccount: Codable, Equatable, Sendable {
    let id: String
    /// The user's id on the server, which outlives a new user name. `nil`
    /// while nobody could tell whose data this is.
    var userId: Int?
    var username: String?
    var deviceId: String?
    /// Set once the server itself has answered for `deviceId`. An id found on
    /// the device may come from an account the app was signed in to earlier.
    var isDeviceConfirmed: Bool?
    /// Whether saves from before accounts were kept apart are this user's,
    /// `nil` until asked.
    var ownsLegacySaves: Bool?
    /// Whether the web player's storage from before it was kept apart is this
    /// user's, `nil` until the server has said.
    var ownsSharedWebStorage: Bool?
    /// The sign-in that added this account, to recognise its user later on.
    var addedBySignInAt: Date?
}

/// A server this app has been signed in to.
nonisolated struct KnownServer: Codable, Equatable, Sendable {
    let id: String
    var urls: [String]
    var accounts: [KnownAccount] = []

    init(id: String, urls: [String], accounts: [KnownAccount] = []) {
        self.id = id
        self.urls = urls
        self.accounts = accounts
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        urls = try container.decode([String].self, forKey: .urls)
        // Without accounts all saves were in one folder named after the server.
        accounts = try container.decodeIfPresent([KnownAccount].self, forKey: .accounts) ?? [KnownAccount(id: id)]
    }
}

/// Records which server the games, and which account the saves on this device
/// belong to.
///
/// Data from before this record existed stays where it is and is listed in
/// `legacy`. No file is ever moved, so there is no half finished state to
/// recover from.
nonisolated struct ServerDataIndex: Codable, Equatable, Sendable {
    struct LegacyEntry: Codable, Equatable, Sendable {
        /// The account the saves were matched or assigned to.
        var owner: String?
        /// The server that has this game.
        var serverId: String?
        /// Servers that have a different game under this id.
        var rejectedBy: Set<String> = []
    }

    var servers: [KnownServer] = []
    var currentServerId: String?
    var currentAccountId: String?
    /// The sign-in the current account was settled for, so the next launch
    /// needs no connection to know who is signed in.
    var settledSignIn: Date?
    /// The first server seen, most likely where the legacy data comes from.
    var originalServerId: String?
    var legacy: [Int: LegacyEntry] = [:]

    func server(ofAccount id: String) -> KnownServer? {
        servers.first { $0.accounts.contains { $0.id == id } }
    }
}

/// Answers how local data looks from the account that is signed in.
nonisolated struct ServerDataView: Equatable, Sendable {
    enum LegacyPlacement: Equatable {
        /// Listed under its own id.
        case shown
        /// Listed under the negated id: playable, but not known to be this
        /// server's game.
        case detached
        /// Belongs to someone else.
        case hidden
    }

    var index: ServerDataIndex
    /// Legacy data this account's own must not be mixed with. Fixed when an
    /// account is activated, so a game never changes its id while it is being
    /// played.
    var detachedIds: Set<Int> = []
    /// Legacy ids that had saves when the account was activated.
    var legacyIdsWithSaves: Set<Int> = []
    /// False while it is not certain who is signed in.
    var isSettled = false

    var currentServerId: String? { index.currentServerId }
    var currentAccountId: String? { index.currentAccountId }

    var currentServer: KnownServer? { index.servers.first { $0.id == currentServerId } }
    var currentAccount: KnownAccount? { currentServer?.accounts.first { $0.id == currentAccountId } }

    /// `nil` until the user has been asked. Only one user of a server can own
    /// the legacy saves.
    var ownsLegacySaves: Bool? {
        isClaimedByAnotherUser ? false : currentAccount?.ownsLegacySaves
    }

    private var isClaimedByAnotherUser: Bool {
        currentServer?.accounts.contains { $0.id != currentAccountId && $0.ownsLegacySaves == true } ?? false
    }

    func serverId(of entry: ServerDataIndex.LegacyEntry) -> String? {
        entry.serverId ?? entry.owner.flatMap { index.server(ofAccount: $0)?.id }
    }

    func placement(ofLegacy romId: Int) -> LegacyPlacement {
        guard currentServerId != nil else { return .shown }
        if let serverId = index.legacy[romId].flatMap(serverId(of:)) {
            return serverId == currentServerId ? .shown : .hidden
        }
        if isClaimedByAnotherUser { return .hidden }
        let isOriginal = currentServerId == index.originalServerId
        return isOriginal && ownsLegacySaves != false && !detachedIds.contains(romId) ? .shown : .detached
    }

    /// The id the app uses for a downloaded game, `nil` when it is not shown.
    /// All accounts of a server share its downloads.
    func visibleROMId(storedId: Int, serverId: String?) -> Int? {
        if let serverId { return serverId == currentServerId ? storedId : nil }
        switch placement(ofLegacy: storedId) {
        case .shown: return storedId
        case .detached: return -storedId
        case .hidden: return nil
        }
    }

    /// The id the app uses for legacy saves, `nil` when they are not shown.
    func visibleLegacySaveId(storedId: Int) -> Int? {
        if placement(ofLegacy: storedId) == .detached { return -storedId }
        return key(for: storedId).accountId == nil ? storedId : nil
    }

    func key(for romId: Int) -> ServerDataKey {
        if romId < 0 { return ServerDataKey(accountId: nil, romId: -romId) }
        return ServerDataKey(accountId: usesLegacySaves(romId) ? nil : currentAccountId, romId: romId)
    }

    private func usesLegacySaves(_ romId: Int) -> Bool {
        guard let entry = index.legacy[romId] else { return false }
        if let owner = entry.owner { return owner == currentAccountId }
        guard placement(ofLegacy: romId) == .shown, !detachedIds.contains(romId) else { return false }
        return serverId(of: entry) == nil || ownsLegacySaves != false
    }

    func canSync(romId: Int) -> Bool {
        guard isSettled, romId > 0, let currentAccountId else { return false }
        return key(for: romId).accountId != nil || index.legacy[romId]?.owner == currentAccountId
    }

    /// Legacy saves are only taken over once the user said whose they are. A
    /// download without saves has nothing to mix up.
    func mayOwnLegacySaves(of romId: Int) -> Bool {
        ownsLegacySaves == true || !legacyIdsWithSaves.contains(romId)
    }

    /// Ids of legacy data without an owner this account could still be.
    var unassignedIds: [Int] {
        guard !isClaimedByAnotherUser else { return [] }
        return index.legacy.filter { $0.value.owner == nil }.keys.sorted()
    }

    /// Ids of legacy data no server is known to have.
    var unmatchedIds: [Int] {
        unassignedIds.filter { index.legacy[$0].flatMap(serverId(of:)) == nil }
    }
}
