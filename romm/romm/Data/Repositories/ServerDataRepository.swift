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
    private let lock = NSLock()
    private var view = ServerDataView(index: ServerDataIndex())
    private var isLoaded = false

    init(
        fileURL: URL = URL.applicationSupportDirectory.appendingPathComponent("server-data.json"),
        files: PServerDataFiles = ServerDataFiles(),
        userDefaults: UserDefaults = .standard
    ) {
        self.fileURL = fileURL
        self.files = files
        self.userDefaults = userDefaults
    }

    // MARK: - PServerDataScope

    var currentServerId: String? { read { $0.currentServerId } }
    func key(for romId: Int) -> ServerDataKey { read { $0.key(for: romId) } }
    func visibleId(storedId: Int, serverId: String?) -> Int? {
        read { $0.visibleId(storedId: storedId, serverId: serverId) }
    }
    func canSync(romId: Int) -> Bool { read { $0.canSync(romId: romId) } }

    // MARK: - Servers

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

    func activate(serverId id: String?, urls: [String]) {
        let addresses = urls.map(Self.normalized)
        write { view in
            let previousId = view.index.currentServerId
            let serverId = id ?? Self.newServerId(for: addresses, in: view.index)
            if let position = view.index.servers.firstIndex(where: { $0.id == serverId }) {
                let known = view.index.servers[position].urls
                view.index.servers[position].urls = known + addresses.filter { !known.contains($0) }
            } else {
                view.index.servers.append(KnownServer(id: serverId, urls: addresses))
            }
            view.index.originalServerId = view.index.originalServerId ?? serverId
            view.index.currentServerId = serverId
            view.currentServerId = serverId
            switchDevice(to: serverId, from: previousId, in: &view.index)
            refreshLegacyEntries(in: &view.index)
            setAsideLegacySavesWithNewerOnes(in: &view.index)
            Self.applyRejections(in: &view)
        }
    }

    func applyRejections() {
        write { Self.applyRejections(in: &$0) }
    }

    func recordDevice(id: String) {
        write { view in
            guard let position = view.index.servers.firstIndex(where: { $0.id == view.currentServerId }) else { return }
            view.index.servers[position].deviceId = id
            view.index.servers[position].isDeviceConfirmed = true
        }
    }

    func dropDevice(id: String) {
        write { view in
            guard let position = view.index.servers.firstIndex(where: { $0.id == view.currentServerId }),
                  view.index.servers[position].deviceId == id else { return }
            view.index.servers[position].deviceId = nil
            view.index.servers[position].isDeviceConfirmed = nil
            if userDefaults.string(forKey: Self.deviceIdKey) == id {
                userDefaults.removeObject(forKey: Self.deviceIdKey)
            }
        }
    }

    // MARK: - Legacy data

    func unassignedIds() -> [Int] {
        read { $0.currentServerId == nil ? [] : $0.unassignedIds }
    }

    @discardableResult
    func assign(storedId: Int) -> Bool {
        write { view in
            guard let serverId = view.currentServerId,
                  let entry = view.index.legacy[storedId], entry.owner == nil else { return false }
            // Both would end up under the same id, and one would hide the other.
            if view.placement(ofLegacy: storedId) == .detached,
               files.hasData(serverId: serverId, romId: storedId) { return false }
            view.index.legacy[storedId]?.owner = serverId
            view.detachedIds.remove(storedId)
            return true
        }
    }

    func reject(storedId: Int) {
        write { view in
            guard let serverId = view.currentServerId else { return }
            view.index.legacy[storedId]?.rejectedBy.insert(serverId)
        }
    }

    // MARK: - Private

    /// The device id is only valid on the server that handed it out.
    private func switchDevice(to serverId: String, from previousId: String?, in index: inout ServerDataIndex) {
        guard let position = index.servers.firstIndex(where: { $0.id == serverId }) else { return }
        let stored = userDefaults.string(forKey: Self.deviceIdKey)
        let isFromOtherServer = index.servers.contains { $0.id != serverId && $0.deviceId == stored }
        if let stored, serverId == previousId || !isFromOtherServer {
            guard index.servers[position].deviceId != stored else { return }
            index.servers[position].deviceId = stored
            index.servers[position].isDeviceConfirmed = nil
        } else {
            userDefaults.set(index.servers[position].deviceId, forKey: Self.deviceIdKey)
        }
    }

    /// Picks up legacy data and drops entries whose data has been deleted.
    private func refreshLegacyEntries(in index: inout ServerDataIndex) {
        guard let onDisk = try? files.legacyRomIds() else {
            Self.logger.error("Could not list the local game data, keeping the known entries")
            return
        }
        index.legacy = index.legacy.filter { onDisk.contains($0.key) }
        for romId in onDisk where index.legacy[romId] == nil {
            index.legacy[romId] = ServerDataIndex.LegacyEntry()
        }
    }

    /// An older app version, installed again for a while, writes without a
    /// server. Listed under the same id, its saves would hide the server's own.
    private func setAsideLegacySavesWithNewerOnes(in index: inout ServerDataIndex) {
        guard let serverId = index.currentServerId else { return }
        for (romId, entry) in index.legacy
        where entry.owner == nil && files.hasSaves(serverId: serverId, romId: romId) {
            index.legacy[romId]?.rejectedBy.insert(serverId)
        }
    }

    private static func applyRejections(in view: inout ServerDataView) {
        guard let serverId = view.currentServerId else { return }
        view.detachedIds = Set(view.index.legacy.filter { $0.value.rejectedBy.contains(serverId) }.keys)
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
        // A download can finish in the background before anyone signs in.
        view.currentServerId = index.currentServerId
        Self.applyRejections(in: &view)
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
