import Foundation

nonisolated extension Notification.Name {
    /// Posted after a sign-in, a sign-out, or once a guessed account is settled.
    static let signedInAccountChanged = Notification.Name("SignedInAccountChanged")
}

/// Keeps the local data of several servers and accounts apart.
nonisolated protocol PServerDataScope: Sendable {
    /// What downloads are filed under, all accounts of a server share them.
    var currentServerId: String? { get }
    /// What saves are filed under.
    var currentAccountId: String? { get }
    /// Changes with every sign-in and sign-out.
    var signInCount: Int { get }
    func key(for romId: Int) -> ServerDataKey
    func visibleROMId(storedId: Int, serverId: String?) -> Int?
    func visibleLegacySaveId(storedId: Int) -> Int?
    /// False while it is not known that a save belongs to the signed in account.
    func canSync(romId: Int) -> Bool
    /// Throws when the data a caller works with is no longer the signed in account's.
    func checkSignIn() throws
}

extension PServerDataScope {
    var currentAccountId: String? { nil }
    var signInCount: Int { 0 }
    func visibleROMId(storedId: Int, serverId: String?) -> Int? { storedId }
    func visibleLegacySaveId(storedId: Int) -> Int? { storedId }
    func checkSignIn() throws {}
}

/// Holds on to the account that is signed in when a sync starts. Signing out
/// ends that sync: its ids mean other games on the next server, and its saves
/// are not the next user's.
nonisolated struct SyncServerScope: PServerDataScope {
    struct SignInChangedError: LocalizedError {
        var errorDescription: String? {
            String(localized: "Sync stopped because the account changed.")
        }
    }

    let signInCount: Int
    private let serverData: PServerDataScope

    init(_ serverData: PServerDataScope) {
        self.serverData = serverData
        self.signInCount = serverData.signInCount
    }

    var currentServerId: String? { serverData.currentServerId }
    var currentAccountId: String? { serverData.currentAccountId }
    func key(for romId: Int) -> ServerDataKey { serverData.key(for: romId) }
    func visibleROMId(storedId: Int, serverId: String?) -> Int? {
        serverData.visibleROMId(storedId: storedId, serverId: serverId)
    }
    func visibleLegacySaveId(storedId: Int) -> Int? { serverData.visibleLegacySaveId(storedId: storedId) }
    func canSync(romId: Int) -> Bool {
        serverData.signInCount == signInCount && serverData.canSync(romId: romId)
    }
    func checkSignIn() throws {
        guard serverData.signInCount == signInCount else { throw SignInChangedError() }
    }
}

/// Everything belongs to one account, for tests and previews.
nonisolated struct SingleServerDataScope: PServerDataScope {
    var currentServerId: String? { nil }
    func key(for romId: Int) -> ServerDataKey { ServerDataKey(accountId: nil, romId: romId) }
    func canSync(romId: Int) -> Bool { true }
}

/// The account to make the current one.
nonisolated enum AccountChoice: Equatable {
    case known(id: String)
    case user(id: Int, name: String)
    /// The server did not say who it is.
    case unnamed
}

/// The part that changes who owns what.
nonisolated protocol PServerDataRepository: PServerDataScope {
    /// Servers seen before, the latest one first.
    func knownServers() -> [KnownServer]
    func knownServer(matching urls: [String]) -> KnownServer?
    var currentAccount: KnownAccount? { get }
    var isSettled: Bool { get }
    /// True when the current account was settled for this very sign-in.
    func isSettled(forSignInAt date: Date) -> Bool

    /// Makes an account the current one, on a new server when `serverId` is `nil`.
    /// `isSettled` is false when it is only a guess, which holds back all syncing.
    func activate(_ account: AccountChoice, serverId: String?, urls: [String], signInAt: Date, isSettled: Bool)
    /// Settles a guess. - Returns: false when it was wrong.
    func settle(userId: Int, name: String, signInAt: Date) -> Bool
    /// Stops all syncing until an account is activated again.
    func signOut()
    /// Applies rejections found since the last activation.
    func applyRejections()
    /// Files a device id the server has just answered for.
    func recordDevice(id: String)
    /// Drops a device id the server does not know.
    func dropDevice(id: String)

    /// True when there are legacy saves nobody has claimed and this account
    /// has not been asked about. `nil` stands for an account not seen yet.
    func needsLegacyAnswer(accountId: String?, serverId: String?) -> Bool
    func answerLegacyQuestion(isOwner: Bool)
    /// Files whether the web player's old storage is the current account's.
    func recordSharedWebStorage(isOwner: Bool)
    /// Names the user of an account that had none.
    func claim(accountId: String, userId: Int, name: String)

    /// Stored ids of legacy data without an owner.
    func unassignedIds() -> [Int]
    /// Those of them no server is known to have.
    func unmatchedIds() -> [Int]
    /// Records that the signed in server has this game. Its saves are taken
    /// over only if they are known to be this account's.
    func match(storedId: Int)
    /// - Returns: false when this account already has its own data for the id.
    @discardableResult
    func assign(storedId: Int) -> Bool
    func reject(storedId: Int)
}
