import Foundation

/// Finds saves by where they are on disk, so nothing is missed because it
/// belongs to someone else or nobody knows whose it is.
final class DeviceSavesRepository: PDeviceSavesRepository {
    /// Shows one account's saves, whoever is signed in.
    private struct FixedAccountScope: PServerDataScope {
        let accountId: String?

        var currentServerId: String? { nil }
        var currentAccountId: String? { accountId }
        func key(for romId: Int) -> ServerDataKey { ServerDataKey(accountId: accountId, romId: romId) }
        func visibleLegacySaveId(storedId: Int) -> Int? { accountId == nil ? storedId : nil }
        func canSync(romId: Int) -> Bool { false }
    }

    private let localROMRepository: PLocalROMRepository
    private let savesFolder: URL
    private let libretroFolder: URL
    private let unpackedROMs: URL
    private let temporaryFolder: URL
    private let fileManager = FileManager.default

    init(
        localROMRepository: PLocalROMRepository,
        documents: URL = .documentsDirectory,
        caches: URL = .cachesDirectory,
        temporaryFolder: URL = FileManager.default.temporaryDirectory
    ) {
        self.localROMRepository = localROMRepository
        self.savesFolder = documents.appendingPathComponent("Saves", isDirectory: true)
        self.libretroFolder = documents.appendingPathComponent("LibretroSaves", isDirectory: true)
        self.unpackedROMs = caches.appendingPathComponent("UnzippedROMs", isDirectory: true)
        self.temporaryFolder = temporaryFolder
    }

    // MARK: - Save store

    func accountIds() throws -> [String?] {
        let names = try contents(of: savesFolder).filter(\.hasDirectoryPath).map(\.lastPathComponent)
        return [nil] + names.filter { Int($0) == nil }.sorted()
    }

    func saves(of accountId: String?) -> PSaveStore {
        LocalSaveStoreRepository(rootDirectory: savesFolder, serverData: FixedAccountScope(accountId: accountId))
    }

    func hasWaitingSaves(_ key: ServerDataKey) -> Bool {
        let folder = SaveStorePaths.romDir(root: savesFolder, key: key).appendingPathComponent("external")
        guard fileManager.fileExists(atPath: folder.path) else { return false }
        return !files(in: folder).isEmpty
    }

    // MARK: - Core files

    func coreSaves() throws -> [CoreSave] {
        let roms = try localROMRepository.romsOfAllServers()
        return try romFolderSaves(roms) + unpackedROMSaves(roms) + libretroSaves(roms) + pspSaves()
    }

    private func romFolderSaves(_ roms: [DownloadedROM]) throws -> [CoreSave] {
        try romFolders().flatMap { folder in
            let path = folder.pathComponents.suffix(2).joined(separator: "/")
            return try deltaSaves(in: folder, of: roms.first { $0.localDirectory == path })
        }
    }

    /// Archives are unpacked into a folder named after them.
    private func unpackedROMSaves(_ roms: [DownloadedROM]) throws -> [CoreSave] {
        try contents(of: unpackedROMs).filter(\.hasDirectoryPath).flatMap { folder in
            let owners = roms.filter { $0.hasFile(withStem: folder.lastPathComponent) }
            return try deltaSaves(in: folder, of: owners.count == 1 ? owners.first : nil)
        }
    }

    /// See `CoreSaveOwnership` for how these files are marked and put aside.
    private func deltaSaves(in folder: URL, of rom: DownloadedROM?) throws -> [CoreSave] {
        try contents(of: folder).compactMap { file in
            guard let name = CoreSaveFileName(file.lastPathComponent), name.isBattery else { return nil }
            let owner = name.owner ?? (try? String(
                contentsOf: folder.appendingPathComponent(name.base + ".owner"), encoding: .utf8
            ))
            let games = owner.map { [Self.key(fileNamePrefix: $0)].compactMap { $0 } } ?? candidates(for: rom)
            return coreSave(at: file, games: games, name: folder.lastPathComponent)
        }
    }

    /// Without a mark only the ROM is known, not whose save it is.
    private func candidates(for rom: DownloadedROM?) -> [ServerDataKey] {
        guard let rom else { return [] }
        return ((try? accountIds()) ?? [nil])
            .filter { accountId in
                guard let accountId, let serverId = rom.serverId else { return true }
                return accountId == serverId || accountId.hasPrefix(serverId + "_user")
            }
            .map { ServerDataKey(accountId: $0, romId: rom.id) }
            .filter { fileManager.fileExists(atPath: SaveStorePaths.romDir(root: savesFolder, key: $0).path) }
    }

    /// One file per game, next to folders the cores manage on their own.
    private func libretroSaves(_ roms: [DownloadedROM]) throws -> [CoreSave] {
        try contents(of: libretroFolder).filter { !$0.hasDirectoryPath }.map { file in
            let stem = file.deletingPathExtension().lastPathComponent
            if let key = Self.key(coreFileStem: stem) { return coreSave(at: file, games: [key], name: stem) }
            // From before the files carried an id, see `LegacySRAMFile`.
            let games = roms.filter { $0.hasFile(withStem: stem) }.flatMap(candidates(for:))
            return coreSave(at: file, games: games, name: stem)
        }
    }

    /// PPSSPP keeps a folder per save, named after the game's nine character
    /// serial. They are never copied to the save store or synced.
    private func pspSaves() throws -> [CoreSave] {
        try contents(of: libretroFolder.appendingPathComponent("PSP/SAVEDATA")).map { folder in
            CoreSave(games: [], name: "PSP " + folder.lastPathComponent.prefix(9), data: nil, modifiedAt: .distantFuture)
        }
    }

    private func coreSave(at url: URL, games: [ServerDataKey], name: String) -> CoreSave {
        let modifiedAt = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        return CoreSave(games: games, name: name, data: try? Data(contentsOf: url), modifiedAt: modifiedAt ?? .distantFuture)
    }

    // MARK: - Deleting

    func deleteAll() throws {
        var firstError: Error?
        func attempt(_ delete: () throws -> Void) {
            do { try delete() } catch { firstError = firstError ?? error }
        }
        for folder in [savesFolder, libretroFolder, unpackedROMs] {
            attempt {
                for item in try contents(of: folder, includingHidden: true) {
                    attempt { try fileManager.removeItem(at: item) }
                }
            }
        }
        // The ROMs of other servers stay, the saves next to them do not.
        // Gambatte works on a copy in the temporary folder.
        attempt {
            for folder in try romFolders() + [temporaryFolder] {
                attempt {
                    for file in try contents(of: folder)
                    where !file.hasDirectoryPath && CoreSaveFileName(file.lastPathComponent) != nil {
                        attempt { try fileManager.removeItem(at: file) }
                    }
                }
            }
        }
        if let firstError { throw firstError }
    }

    // MARK: - Files

    private func romFolders() throws -> [URL] {
        try contents(of: localROMRepository.romsBaseURL).filter(\.hasDirectoryPath)
            .flatMap { try contents(of: $0).filter(\.hasDirectoryPath) }
    }

    private func contents(of folder: URL, includingHidden: Bool = false) throws -> [URL] {
        guard fileManager.fileExists(atPath: folder.path) else { return [] }
        return try fileManager.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: includingHidden ? [] : .skipsHiddenFiles
        )
    }

    private func files(in folder: URL) -> [URL] {
        let all = fileManager.enumerator(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
        return (all?.allObjects as? [URL] ?? []).filter { !$0.hasDirectoryPath }
    }

    // MARK: - Names

    /// `<account>-<rom id>` or `<rom id>`, see `ServerDataKey.fileNamePrefix`.
    /// A file put aside a second time has a UUID in front.
    private static func key(fileNamePrefix prefix: String) -> ServerDataKey? {
        guard let match = prefix.wholeMatch(of: /(?:[0-9A-F-]{36}-)?(?:(server_[^-]+)-)?(\d+)/),
              let romId = Int(match.2) else { return nil }
        return ServerDataKey(accountId: match.1.map(String.init), romId: romId)
    }

    private static func key(coreFileStem stem: String) -> ServerDataKey? {
        guard let match = stem.prefixMatch(of: /((?:server_[^-]+-)?\d+)-/) else { return nil }
        return key(fileNamePrefix: String(match.1))
    }
}

/// `<rom>.sav`, or `<rom>.sav.<owner>` for a file that was put aside.
private struct CoreSaveFileName {
    let base: String
    let owner: String?
    let isBattery: Bool

    init?(_ fileName: String) {
        guard let match = fileName.wholeMatch(of: /(.+?\.(sav|srm|dsv|rtc))(?:\.([^.]+))?/.ignoresCase()) else { return nil }
        base = String(match.1)
        owner = match.3.map(String.init).flatMap { ["owner", "temp"].contains($0) ? nil : $0 }
        isBattery = match.2.lowercased() != "rtc" && (match.3 == nil || owner != nil)
    }
}

private extension DownloadedROM {
    func hasFile(withStem stem: String) -> Bool {
        files.contains { ($0.fileName as NSString).deletingPathExtension.lowercased() == stem.lowercased() }
    }
}
