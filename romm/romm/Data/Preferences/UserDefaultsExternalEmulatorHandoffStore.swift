import Foundation

/// Persists handed-off ROM ids as one id list per target, which keeps `forget`
/// cheap and avoids scattering a key per ROM across UserDefaults.
final class UserDefaultsExternalEmulatorHandoffStore: PExternalEmulatorHandoffStore {

    private let keyPrefix = "externalEmulator.handoff."
    /// Deliberately a second key rather than a richer value under the first one,
    /// so installations from before the identifier cache keep their handoff state.
    private let identifierKeyPrefix = "externalEmulator.gameIdentifier."
    private let pasteboardCopyKeyPrefix = "externalEmulator.pasteboardCopy."
    private let handoffIntroKeyPrefix = "externalEmulator.handoffIntroSeen."
    private let userDefaults: UserDefaults
    private let serverData: PServerDataScope

    init(userDefaults: UserDefaults = .standard, serverData: PServerDataScope = ServerDataRepository.shared) {
        self.userDefaults = userDefaults
        self.serverData = serverData
    }

    func hasHandedOff(romId: Int, to target: ExternalEmulatorID) -> Bool {
        contains(romId: romId, inKey: key(for: target))
    }

    func markHandedOff(romId: Int, to target: ExternalEmulatorID) {
        insert(romId: romId, intoKey: key(for: target))
    }

    func forget(romId: Int) {
        for target in ExternalEmulatorID.allCases {
            remove(romId: romId, fromKey: key(for: target))
            remove(romId: romId, fromKey: pasteboardCopyKey(for: target))
        }
        // The ROM may have been replaced by a different dump under the same id,
        // so a cached content hash is no longer trustworthy either.
        for kind in ExternalGameIdentifierKind.allCases {
            var identifiers = gameIdentifiers(for: kind)
            guard identifiers.removeValue(forKey: serverData.key(for: romId).path) != nil else { continue }
            userDefaults.set(identifiers, forKey: identifierKey(for: kind))
        }
    }

    func hasCopiedToPasteboard(romId: Int, to target: ExternalEmulatorID) -> Bool {
        contains(romId: romId, inKey: pasteboardCopyKey(for: target))
    }

    func markCopiedToPasteboard(romId: Int, to target: ExternalEmulatorID) {
        insert(romId: romId, intoKey: pasteboardCopyKey(for: target))
    }

    func cachedGameIdentifier(romId: Int, kind: ExternalGameIdentifierKind) -> String? {
        gameIdentifiers(for: kind)[serverData.key(for: romId).path]
    }

    func cacheGameIdentifier(_ identifier: String, romId: Int, kind: ExternalGameIdentifierKind) {
        // A file name is free to work out again, caching it would only add a way
        // for it to go stale.
        guard kind != .fileName else { return }
        var identifiers = gameIdentifiers(for: kind)
        identifiers[serverData.key(for: romId).path] = identifier
        userDefaults.set(identifiers, forKey: identifierKey(for: kind))
    }

    func hasSeenHandoffIntro(for target: ExternalEmulatorID) -> Bool {
        userDefaults.bool(forKey: handoffIntroKey(for: target))
    }

    func markHandoffIntroSeen(for target: ExternalEmulatorID) {
        userDefaults.set(true, forKey: handoffIntroKey(for: target))
    }

    // MARK: - Private

    /// RetroArch handoffs before #229 were reported as sent but never reached
    /// its library, so its state starts over under a new key.
    private func key(for target: ExternalEmulatorID) -> String {
        target == .retroarch ? keyPrefix + target.rawValue + ".v2" : keyPrefix + target.rawValue
    }

    private func pasteboardCopyKey(for target: ExternalEmulatorID) -> String {
        pasteboardCopyKeyPrefix + target.rawValue
    }

    private func handoffIntroKey(for target: ExternalEmulatorID) -> String {
        handoffIntroKeyPrefix + target.rawValue
    }

    private func identifierKey(for kind: ExternalGameIdentifierKind) -> String {
        identifierKeyPrefix + kind.rawValue
    }

    private func gameIdentifiers(for kind: ExternalGameIdentifierKind) -> [String: String] {
        userDefaults.dictionary(forKey: identifierKey(for: kind)) as? [String: String] ?? [:]
    }

    private func romIds(forKey key: String) -> Set<Int> {
        Set(userDefaults.array(forKey: key) as? [Int] ?? [])
    }

    /// Every account gets a list of its own, ids mean different games elsewhere.
    private func location(of romId: Int, inKey key: String) -> (key: String, romId: Int) {
        let data = serverData.key(for: romId)
        return (data.accountId.map { "\(key).\($0)" } ?? key, data.romId)
    }

    private func contains(romId: Int, inKey key: String) -> Bool {
        let (key, romId) = location(of: romId, inKey: key)
        return romIds(forKey: key).contains(romId)
    }

    private func insert(romId: Int, intoKey key: String) {
        let (key, romId) = location(of: romId, inKey: key)
        var ids = romIds(forKey: key)
        guard ids.insert(romId).inserted else { return }
        userDefaults.set(Array(ids), forKey: key)
    }

    private func remove(romId: Int, fromKey key: String) {
        let (key, romId) = location(of: romId, inKey: key)
        var ids = romIds(forKey: key)
        guard ids.remove(romId) != nil else { return }
        userDefaults.set(Array(ids), forKey: key)
    }
}
