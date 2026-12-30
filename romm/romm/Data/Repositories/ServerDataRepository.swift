import CryptoKit
import Foundation
import os

/// Keeps `ServerDataIndex` on disk and answers from memory.
///
/// Reads happen on any thread, while a download is filed away for example, so
/// the state is guarded by a lock.
nonisolated final class ServerDataRepository: PServerDataRepository, @unchecked Sendable {
    static let shared = ServerDataRepository()

    private static let deviceIdKey = "sync.deviceId"
    /// The app's own `Logger` is bound to the main actor.
    private static let logger = os.Logger(subsystem: "romm", category: "ServerData")

    private let fileURL: URL
    private let files: PServerDataFiles
    private let userDefaults: UserDefaults
    private let notificationCenter: NotificationCenter
    private let lock = NSLock()
    private var view = ServerDataView(index: ServerDataIndex())
    private var isLoaded = false
    private var signIns = 0

    init(
        fileURL: URL = URL.applicationSupportDirectory.appendingPathComponent("server-data.json"),
        files: PServerDataFiles = ServerDataFiles(),
        userDefaults: UserDefaults = .standard,
        notificationCenter: NotificationCenter = .default
    ) {
        self.fileURL = fileURL
        self.files = files
        self.userDefaults = userDefaults
        self.notificationCenter = notificationCenter
    }

    // MARK: - PServerDataScope

    var currentServerId: String? { read { $0.currentServerId } }
    var currentAccountId: String? { read { $0.currentAccountId } }
    var signInCount: Int { lock.withLock { signIns } }
    func key(for romId: Int) -> ServerDataKey { read { $0.key(for: romId) } }
    func visibleROMId(storedId: Int, serverId: String?) -> Int? {
        read { $0.visibleROMId(storedId: storedId, serverId: serverId) }
    }
    func visibleLegacySaveId(storedId: Int) -> Int? { read { $0.visibleLegacySaveId(storedId: storedId) } }
    func canSync(romId: Int) -> Bool { read { $0.canSync(romId: romId) } }

    // MARK: - Servers and accounts

    func knownServers() -> [KnownServer] {
        read { view in
            view.index.servers.filter { $0.id == view.index.currentServerId }
                + view.index.servers.filter { $0.id != view.index.currentServerId }.reversed()
        }
    }

    func knownServer(matching urls: [String]) -> KnownServer? {
        let wanted = Set(urls.map(Self.normalized))
        return knownServers().first { !wanted.isDisjoint(with: $0.urls) }
    }

    var currentAccount: KnownAccount? { read { $0.currentAccount } }
    var isSettled: Bool { read { $0.isSettled } }

    func isSettled(forSignInAt date: Date) -> Bool {
        read { $0.currentAccount != nil && $0.index.settledSignIn == date }
    }

    func activate(_ account: AccountChoice, serverId id: String?, urls: [String], signInAt: Date, isSettled: Bool) {
        let addresses = urls.map(Self.normalized)
        write { view in
            let previousAccountId = view.index.currentAccountId
            let serverId = addServer(id, addresses: addresses, to: &view.index)
            let accountId = addAccount(account, serverId: serverId, signInAt: signInAt, to: &view.index)
            view.index.originalServerId = view.index.originalServerId ?? serverId
            view.index.currentServerId = serverId
            view.index.currentAccountId = accountId
            view.index.settledSignIn = isSettled ? signInAt : nil
            view.isSettled = isSettled
            signIns += 1
            switchDevice(to: accountId, from: previousAccountId, in: &view.index)
            refreshLegacyEntries(in: &view)
            applyRejections(in: &view)
        }
        postAccountChange()
    }

    func settle(userId: Int, name: String, signInAt: Date) -> Bool {
        defer { postAccountChange() }
        return write { view in
            guard let account = view.currentAccount else { return true }
            let isTaken = view.currentServer?.accounts.contains { $0.id != account.id && $0.userId == userId } ?? false
            guard (account.userId ?? userId) == userId, !isTaken else {
                view.index.settledSignIn = nil
                view.isSettled = false
                return false
            }
            // An unnamed account from an earlier sign-in may be someone else's.
            guard account.userId != nil || view.isSettled || account.addedBySignInAt == signInAt else { return true }
            updateAccount(account.id, in: &view.index) {
                $0.userId = userId
                $0.username = name
            }
            view.index.settledSignIn = signInAt
            view.isSettled = true
            return true
        }
    }

    func signOut() {
        write { view in
            view.isSettled = false
            signIns += 1
        }
        postAccountChange()
    }

    func applyRejections() {
        write { applyRejections(in: &$0) }
    }

    func recordDevice(id: String) {
        write { view in
            guard let accountId = view.currentAccountId else { return }
            updateAccount(accountId, in: &view.index) {
                $0.deviceId = id
                $0.isDeviceConfirmed = true
            }
        }
    }

    func dropDevice(id: String) {
        write { view in
            guard let account = view.currentAccount, account.deviceId == id else { return }
            updateAccount(account.id, in: &view.index) {
                $0.deviceId = nil
                $0.isDeviceConfirmed = nil
            }
            if userDefaults.string(forKey: Self.deviceIdKey) == id {
                userDefaults.removeObject(forKey: Self.deviceIdKey)
            }
        }
    }

    // MARK: - Legacy data

    func needsLegacyAnswer(accountId: String?, serverId: String?) -> Bool {
        guard let idsWithSaves = try? files.legacySaveIds(), !idsWithSaves.isEmpty else { return false }
        return read { view in
            let accounts = view.index.servers.first { $0.id == serverId }?.accounts ?? []
            guard !accounts.contains(where: { $0.ownsLegacySaves == true }),
                  accounts.first(where: { $0.id == accountId })?.ownsLegacySaves == nil else { return false }
            return idsWithSaves.contains { view.index.legacy[$0]?.owner == nil }
        }
    }

    func answerLegacyQuestion(isOwner: Bool) {
        write { view in
            guard let accountId = view.currentAccountId else { return }
            updateAccount(accountId, in: &view.index) { $0.ownsLegacySaves = isOwner }
            guard isOwner else { return }
            for romId in view.unassignedIds where !view.detachedIds.contains(romId) {
                guard let entry = view.index.legacy[romId],
                      view.serverId(of: entry) == view.currentServerId else { continue }
                view.index.legacy[romId]?.owner = accountId
            }
        }
    }

    func recordSharedWebStorage(isOwner: Bool) {
        write { view in
            guard let accountId = view.currentAccountId else { return }
            updateAccount(accountId, in: &view.index) { $0.ownsSharedWebStorage = isOwner }
        }
    }

    func claim(accountId: String, userId: Int, name: String) {
        write { view in
            updateAccount(accountId, in: &view.index) {
                guard $0.userId == nil else { return }
                $0.userId = userId
                $0.username = name
            }
        }
    }

    func unassignedIds() -> [Int] {
        read { $0.currentServerId == nil ? [] : $0.unassignedIds }
    }

    func unmatchedIds() -> [Int] {
        read { $0.currentServerId == nil ? [] : $0.unmatchedIds }
    }

    func match(storedId: Int) {
        write { view in
            guard view.isSettled, view.unmatchedIds.contains(storedId) else { return }
            if view.mayOwnLegacySaves(of: storedId) {
                takeOver(storedId, in: &view)
            } else if view.ownsLegacySaves == false {
                let serverId = view.currentServerId
                view.index.legacy[storedId]?.serverId = serverId
            }
        }
    }

    @discardableResult
    func assign(storedId: Int) -> Bool {
        write { view in
            guard view.isSettled, view.unassignedIds.contains(storedId) else { return false }
            return takeOver(storedId, in: &view)
        }
    }

    func reject(storedId: Int) {
        write { view in
            guard let serverId = view.currentServerId else { return }
            view.index.legacy[storedId]?.rejectedBy.insert(serverId)
        }
    }

    // MARK: - Private

    /// Only outside the lock, observers read from here.
    private func postAccountChange() {
        notificationCenter.post(name: .signedInAccountChanged, object: nil)
    }

    /// Both would end up under the same id, and one would hide the other, so
    /// this refuses when the account already has data of its own.
    @discardableResult
    private func takeOver(_ romId: Int, in view: inout ServerDataView) -> Bool {
        guard let serverId = view.currentServerId, let accountId = view.currentAccountId,
              !files.hasSaves(accountId: accountId, romId: romId) else { return false }
        if view.placement(ofLegacy: romId) == .detached, files.hasROM(serverId: serverId, romId: romId) { return false }
        view.index.legacy[romId]?.owner = accountId
        view.index.legacy[romId]?.serverId = serverId
        view.detachedIds.remove(romId)
        return true
    }

    private func addServer(_ id: String?, addresses: [String], to index: inout ServerDataIndex) -> String {
        let serverId = id ?? Self.newServerId(for: addresses, in: index)
        if let position = index.servers.firstIndex(where: { $0.id == serverId }) {
            let known = index.servers[position].urls
            index.servers[position].urls = known + addresses.filter { !known.contains($0) }
        } else {
            // Left from an index that is lost, so it is not known whose it is.
            let hasUnnamedSaves = files.hasSaves(accountId: serverId)
            index.servers.append(KnownServer(
                id: serverId, urls: addresses, accounts: hasUnnamedSaves ? [KnownAccount(id: serverId)] : []
            ))
        }
        return serverId
    }

    private func addAccount(
        _ choice: AccountChoice, serverId: String, signInAt: Date, to index: inout ServerDataIndex
    ) -> String {
        guard let position = index.servers.firstIndex(where: { $0.id == serverId }) else { return serverId }
        let known = index.servers[position].accounts
        switch choice {
        case .known(let id):
            return id
        case .user(let userId, let name):
            if let account = known.firstIndex(where: { $0.userId == userId }) {
                index.servers[position].accounts[account].username = name
                return known[account].id
            }
            let account = KnownAccount(
                id: "\(serverId)_user\(userId)", userId: userId, username: name, addedBySignInAt: signInAt
            )
            index.servers[position].accounts.append(account)
            return account.id
        case .unnamed:
            let isFree = !known.contains { $0.id == serverId }
            let account = KnownAccount(
                id: isFree ? serverId : "\(serverId)_unnamed\(known.count)", addedBySignInAt: signInAt
            )
            index.servers[position].accounts.append(account)
            return account.id
        }
    }

    private func updateAccount(
        _ id: String, in index: inout ServerDataIndex, _ change: (inout KnownAccount) -> Void
    ) {
        for server in index.servers.indices {
            guard let account = index.servers[server].accounts.firstIndex(where: { $0.id == id }) else { continue }
            change(&index.servers[server].accounts[account])
            return
        }
    }

    /// The device id is only valid for the account it was handed out to.
    private func switchDevice(to accountId: String, from previousId: String?, in index: inout ServerDataIndex) {
        let accounts = index.servers.flatMap(\.accounts)
        guard let account = accounts.first(where: { $0.id == accountId }) else { return }
        let stored = userDefaults.string(forKey: Self.deviceIdKey)
        let isFromOtherAccount = accounts.contains { $0.id != accountId && $0.deviceId == stored }
        if let stored, accountId == previousId || !isFromOtherAccount {
            guard account.deviceId != stored else { return }
            updateAccount(accountId, in: &index) {
                $0.deviceId = stored
                $0.isDeviceConfirmed = nil
            }
        } else {
            userDefaults.set(account.deviceId, forKey: Self.deviceIdKey)
        }
    }

    /// Picks up legacy data and drops entries whose data has been deleted.
    private func refreshLegacyEntries(in view: inout ServerDataView) {
        guard let onDisk = try? files.legacyRomIds(), let withSaves = try? files.legacySaveIds() else {
            Self.logger.error("Could not list the local game data, keeping the known entries")
            return
        }
        view.legacyIdsWithSaves = withSaves
        view.index.legacy = view.index.legacy.filter { onDisk.contains($0.key) }
        let added = onDisk.subtracting(view.index.legacy.keys)
        for romId in added {
            view.index.legacy[romId] = ServerDataIndex.LegacyEntry()
        }
        // An older app version was used in between, maybe by someone else.
        if !added.isDisjoint(with: withSaves) { forgetLegacyAnswers(in: &view.index) }
    }

    private func forgetLegacyAnswers(in index: inout ServerDataIndex) {
        for account in index.servers.flatMap(\.accounts) {
            updateAccount(account.id, in: &index) { $0.ownsLegacySaves = nil }
        }
    }

    /// Besides rejected games this covers an older app version, installed
    /// again for a while, that writes without an account. Listed under the
    /// same id, its saves would hide the account's own.
    private func applyRejections(in view: inout ServerDataView) {
        guard let serverId = view.currentServerId, let accountId = view.currentAccountId else { return }
        view.detachedIds = Set(view.index.legacy.filter { romId, entry in
            entry.rejectedBy.contains(serverId)
                || (entry.owner == nil && files.hasSaves(accountId: accountId, romId: romId))
        }.keys)
    }

    private static func normalized(_ url: String) -> String {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard var parts = URLComponents(string: trimmed) else { return trimmed.lowercased() }
        parts.scheme = parts.scheme?.lowercased()
        parts.host = parts.host?.lowercased()
        return parts.string ?? trimmed
    }

    /// Made from the address, so a lost index still finds the server's folders.
    private static func newServerId(for urls: [String], in index: ServerDataIndex) -> String {
        let digest = SHA256.hash(data: Data((urls.first ?? "").utf8))
        let base = "server_" + digest.prefix(6).map { String(format: "%02x", $0) }.joined()
        guard index.servers.contains(where: { $0.id == base }) else { return base }
        return base + "_\(index.servers.count)"
    }

    private func read<T>(_ body: (ServerDataView) -> T) -> T {
        lock.withLock {
            loadIfNeeded()
            return body(view)
        }
    }

    @discardableResult
    private func write<T>(_ body: (inout ServerDataView) -> T) -> T {
        lock.withLock {
            loadIfNeeded()
            var changed = view
            let result = body(&changed)
            // Decided without knowing what is stored, so it must not stick.
            guard isLoaded else { return result }
            let needsSave = changed.index != view.index
            view = changed
            if needsSave { save() }
            return result
        }
    }

    /// An index that is there but cannot be read, before the first unlock for
    /// example, is tried again next time and not overwritten until then.
    private func loadIfNeeded() {
        guard !isLoaded else { return }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            isLoaded = true
            return
        }
        guard let data = try? Data(contentsOf: fileURL) else { return }
        isLoaded = true
        do {
            use(try JSONDecoder().decode(ServerDataIndex.self, from: data))
        } catch {
            Self.logger.error("The server data index is damaged, going back to its copy: \(error)")
            let aside = fileURL.appendingPathExtension("damaged")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: fileURL, to: aside)
            guard let copy = try? Data(contentsOf: copyURL),
                  let index = try? JSONDecoder().decode(ServerDataIndex.self, from: copy) else { return }
            use(index)
            save()
        }
    }

    private func use(_ index: ServerDataIndex) {
        view.index = index
        // Without accounts there was one folder per server.
        view.index.currentAccountId = index.currentAccountId ?? index.currentServerId
        applyRejections(in: &view)
    }

    /// Without the index, a server that has moved could not be linked to its
    /// folder any more, so there is a second copy.
    private var copyURL: URL { fileURL.appendingPathExtension("copy") }

    private func save() {
        guard isLoaded else { return }
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            let data = try JSONEncoder().encode(view.index)
            try data.write(to: fileURL, options: .atomic)
            try data.write(to: copyURL, options: .atomic)
        } catch {
            Self.logger.error("Saving the server data index failed: \(error)")
        }
    }
}
