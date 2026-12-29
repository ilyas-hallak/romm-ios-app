import Foundation

final class LocalSaveStoreRepository: PSaveStore {
    private let rootDirectory: URL
    private let serverData: PServerDataScope
    private let fileManager = FileManager.default

    init(rootDirectory: URL, serverData: PServerDataScope = SingleServerDataScope()) {
        self.rootDirectory = rootDirectory
        self.serverData = serverData
    }

    convenience init() {
        self.init(
            rootDirectory: SaveStorePaths.defaultRootDirectory(),
            serverData: ServerDataRepository.shared
        )
    }

    // MARK: - Library

    func listRomIds() throws -> [Int] {
        var romIds = Set(try storedIds(in: rootDirectory).compactMap {
            serverData.visibleLegacySaveId(storedId: $0)
        })
        if let accountId = serverData.currentAccountId {
            romIds.formUnion(try storedIds(in: rootDirectory.appendingPathComponent(accountId)))
        }
        return romIds.sorted()
    }

    /// One directory per ROM id. Anything whose name is not a number is
    /// an account's folder or was not put there by this store.
    private func storedIds(in directory: URL) throws -> [Int] {
        guard fileManager.fileExists(atPath: directory.path) else { return [] }
        return try fileManager.contentsOfDirectory(atPath: directory.path).compactMap { Int($0) }
    }

    // MARK: - Battery

    func readBattery(romId: Int) throws -> Data? {
        try serverData.checkSignIn()
        let url = SaveStorePaths.batteryURL(root: rootDirectory, key: serverData.key(for: romId))
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    func writeBattery(romId: Int, data: Data) throws {
        try serverData.checkSignIn()
        try ensureDir(romId: romId)
        try data.write(to: SaveStorePaths.batteryURL(root: rootDirectory, key: serverData.key(for: romId)), options: .atomic)
    }

    func batteryModifiedAt(romId: Int) -> Date? {
        let url = SaveStorePaths.batteryURL(root: rootDirectory, key: serverData.key(for: romId))
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        let attrs = try? url.resourceValues(forKeys: [.contentModificationDateKey])
        return attrs?.contentModificationDate
    }

    func setBatteryModifiedAt(romId: Int, date: Date) throws {
        try serverData.checkSignIn()
        let url = SaveStorePaths.batteryURL(root: rootDirectory, key: serverData.key(for: romId))
        guard fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    func confirmedBatteryHash(romId: Int) throws -> String? {
        try serverData.checkSignIn()
        let url = SaveStorePaths.confirmedBatteryURL(root: rootDirectory, key: serverData.key(for: romId))
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        return try String(contentsOf: url, encoding: .utf8)
    }

    func confirmBattery(romId: Int, contentHash: String) throws {
        try serverData.checkSignIn()
        let key = serverData.key(for: romId)
        // A folder without a save would still count as this server's data.
        guard fileManager.fileExists(atPath: SaveStorePaths.batteryURL(root: rootDirectory, key: key).path) else { return }
        let url = SaveStorePaths.confirmedBatteryURL(root: rootDirectory, key: key)
        try Data(contentHash.utf8).write(to: url, options: .atomic)
        // Both sides hold the same save now, nothing is left to decide.
        if isBatteryOnServer(romId: romId) { try setBatteryUndecided(romId: romId, false) }
    }

    func isBatteryUndecided(romId: Int) -> Bool {
        fileManager.fileExists(
            atPath: SaveStorePaths.undecidedBatteryURL(root: rootDirectory, key: serverData.key(for: romId)).path
        )
    }

    func setBatteryUndecided(romId: Int, _ isUndecided: Bool) throws {
        try serverData.checkSignIn()
        let url = SaveStorePaths.undecidedBatteryURL(root: rootDirectory, key: serverData.key(for: romId))
        guard isUndecided else { return removeIfExists(url) }
        try ensureDir(romId: romId)
        try Data().write(to: url)
    }

    func batteryChosenAt(romId: Int) -> Date? {
        let url = SaveStorePaths.chosenBatteryURL(root: rootDirectory, key: serverData.key(for: romId))
        return try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    func markBatteryChosen(romId: Int) throws {
        try serverData.checkSignIn()
        try ensureDir(romId: romId)
        let url = SaveStorePaths.chosenBatteryURL(root: rootDirectory, key: serverData.key(for: romId))
        try Data().write(to: url, options: .atomic)
    }

    func backupBattery(romId: Int, data: Data, origin: BatteryBackupOrigin) throws {
        try serverData.checkSignIn()
        let dir = SaveStorePaths.backupsDir(root: rootDirectory, key: serverData.key(for: romId))
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        // Kept once, under its newest date, so repeats cannot crowd out the rest.
        let same = try listBatteryBackups(romId: romId).map { dir.appendingPathComponent($0.fileName) }
            .filter { (try? Data(contentsOf: $0)) == data }
        try data.write(to: unusedBackupURL(in: dir, origin: origin), options: .atomic)
        same.forEach(removeIfExists)
        try pruneBackups(romId: romId)
    }

    /// Two backups in the same millisecond would share a name.
    private func unusedBackupURL(in dir: URL, origin: BatteryBackupOrigin) -> URL {
        var date = Date()
        while true {
            let url = dir.appendingPathComponent(BatteryBackupNaming.fileName(at: date, origin: origin))
            guard fileManager.fileExists(atPath: url.path) else { return url }
            date += 0.001
        }
    }

    func listBatteryBackups(romId: Int) throws -> [BatteryBackup] {
        let dir = SaveStorePaths.backupsDir(root: rootDirectory, key: serverData.key(for: romId))
        guard fileManager.fileExists(atPath: dir.path) else { return [] }
        return try fileManager.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])
            .compactMap { url in
                BatteryBackupNaming.backup(
                    fileName: url.lastPathComponent,
                    sizeBytes: (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                )
            }
            .sorted { $0.date > $1.date }
    }

    func readBatteryBackup(romId: Int, fileName: String) throws -> Data {
        try serverData.checkSignIn()
        let dir = SaveStorePaths.backupsDir(root: rootDirectory, key: serverData.key(for: romId))
        return try Data(contentsOf: dir.appendingPathComponent(fileName))
    }

    private func pruneBackups(romId: Int) throws {
        let dir = SaveStorePaths.backupsDir(root: rootDirectory, key: serverData.key(for: romId))
        guard fileManager.fileExists(atPath: dir.path) else { return }
        let names = try fileManager.contentsOfDirectory(atPath: dir.path)
        for name in BatteryBackupNaming.namesToPrune(existing: names) {
            removeIfExists(dir.appendingPathComponent(name))
        }
    }

    // MARK: - State

    func listStates(romId: Int) throws -> [SaveStateEntry] {
        let dir = SaveStorePaths.statesDir(root: rootDirectory, key: serverData.key(for: romId))
        guard fileManager.fileExists(atPath: dir.path) else { return [] }
        let urls = try fileManager.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.contentModificationDateKey]
        )
        return urls.compactMap { url in
            let name = url.deletingPathExtension().lastPathComponent
            guard url.pathExtension == SaveStorePaths.stateFileExtension, let slot = Int(name) else { return nil }
            let attrs = try? url.resourceValues(forKeys: [.contentModificationDateKey])
            // An unreadable timestamp must lose any newer-than comparison, not win it.
            return SaveStateEntry(
                slot: slot,
                modifiedAt: attrs?.contentModificationDate ?? Date(timeIntervalSince1970: 0)
            )
        }
    }

    func readState(romId: Int, slot: Int) throws -> Data? {
        try serverData.checkSignIn()
        let url = SaveStorePaths.stateURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    func writeState(romId: Int, slot: Int, data: Data) throws {
        try serverData.checkSignIn()
        try ensureDir(romId: romId)
        let dir = SaveStorePaths.statesDir(root: rootDirectory, key: serverData.key(for: romId))
        try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: SaveStorePaths.stateURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot), options: .atomic)
        removeIfExists(SaveStorePaths.foreignMarkerURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot))
    }

    func deleteState(romId: Int, slot: Int) throws {
        try serverData.checkSignIn()
        let url = SaveStorePaths.stateURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot)
        if fileManager.fileExists(atPath: url.path) {
            try fileManager.removeItem(at: url)
        }
        let thumb = SaveStorePaths.thumbURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot)
        if fileManager.fileExists(atPath: thumb.path) {
            try fileManager.removeItem(at: thumb)
        }
        removeIfExists(SaveStorePaths.stateBaselineURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot))
        removeIfExists(SaveStorePaths.foreignMarkerURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot))
    }

    func stateModifiedAt(romId: Int, slot: Int) -> Date? {
        let url = SaveStorePaths.stateURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        let attrs = try? url.resourceValues(forKeys: [.contentModificationDateKey])
        return attrs?.contentModificationDate
    }

    func setStateModifiedAt(romId: Int, slot: Int, date: Date) throws {
        try serverData.checkSignIn()
        let url = SaveStorePaths.stateURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot)
        guard fileManager.fileExists(atPath: url.path) else { return }
        try fileManager.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    func markStateFromOtherEmulator(romId: Int, slot: Int) throws {
        try serverData.checkSignIn()
        try Data().write(to: SaveStorePaths.foreignMarkerURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot))
    }

    func isStateFromOtherEmulator(romId: Int, slot: Int) -> Bool {
        fileManager.fileExists(atPath: SaveStorePaths.foreignMarkerURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot).path)
    }

    // MARK: - Thumbnail

    func readThumbnail(romId: Int, slot: Int) throws -> Data? {
        let url = SaveStorePaths.thumbURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    func writeThumbnail(romId: Int, slot: Int, data: Data) throws {
        try ensureDir(romId: romId)
        try fileManager.createDirectory(
            at: SaveStorePaths.statesDir(root: rootDirectory, key: serverData.key(for: romId)),
            withIntermediateDirectories: true
        )
        try data.write(to: SaveStorePaths.thumbURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot), options: .atomic)
    }

    func deleteThumbnail(romId: Int, slot: Int) throws {
        try serverData.checkSignIn()
        removeIfExists(SaveStorePaths.thumbURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot))
    }

    // MARK: - Sync baseline

    func readStateBaseline(romId: Int, slot: Int) throws -> StateSyncBaseline? {
        let url = SaveStorePaths.stateBaselineURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot)
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(StateSyncBaseline.self, from: data)
    }

    func writeStateBaseline(romId: Int, slot: Int, baseline: StateSyncBaseline) throws {
        try serverData.checkSignIn()
        try fileManager.createDirectory(
            at: SaveStorePaths.statesDir(root: rootDirectory, key: serverData.key(for: romId)),
            withIntermediateDirectories: true
        )
        let data = try JSONEncoder().encode(baseline)
        try data.write(to: SaveStorePaths.stateBaselineURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot), options: .atomic)
    }

    // MARK: - Undo Save

    func backupSlotForUndoSave(romId: Int, slot: Int) throws {
        try serverData.checkSignIn()
        try ensureDir(romId: romId)
        try fileManager.createDirectory(
            at: SaveStorePaths.statesDir(root: rootDirectory, key: serverData.key(for: romId)),
            withIntermediateDirectories: true
        )
        try copyOverwrite(
            from: SaveStorePaths.stateURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot),
            to: SaveStorePaths.undoSaveStateURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot)
        )
        try copyOverwrite(
            from: SaveStorePaths.thumbURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot),
            to: SaveStorePaths.undoSaveThumbURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot)
        )
        try copyOverwrite(
            from: SaveStorePaths.foreignMarkerURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot),
            to: SaveStorePaths.undoSaveForeignMarkerURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot)
        )
    }

    func restoreSlotFromUndoSave(romId: Int, slot: Int) throws -> Bool {
        let stateSrc = SaveStorePaths.undoSaveStateURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot)
        guard fileManager.fileExists(atPath: stateSrc.path) else {
            try deleteState(romId: romId, slot: slot)
            removeIfExists(SaveStorePaths.undoSaveStateURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot))
            removeIfExists(SaveStorePaths.undoSaveThumbURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot))
            removeIfExists(SaveStorePaths.undoSaveForeignMarkerURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot))
            return true
        }
        try copyOverwrite(
            from: stateSrc,
            to: SaveStorePaths.stateURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot)
        )
        try copyOverwrite(
            from: SaveStorePaths.undoSaveThumbURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot),
            to: SaveStorePaths.thumbURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot)
        )
        try copyOverwrite(
            from: SaveStorePaths.undoSaveForeignMarkerURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot),
            to: SaveStorePaths.foreignMarkerURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot)
        )
        removeIfExists(stateSrc)
        removeIfExists(SaveStorePaths.undoSaveThumbURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot))
        removeIfExists(SaveStorePaths.undoSaveForeignMarkerURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot))
        return true
    }

    func hasUndoSave(romId: Int, slot: Int) -> Bool {
        fileManager.fileExists(
            atPath: SaveStorePaths.undoSaveStateURL(root: rootDirectory, key: serverData.key(for: romId), slot: slot).path
        )
    }

    // MARK: - Undo Load

    func writeUndoLoadSnapshot(romId: Int, stateData: Data, thumbnailData: Data?) throws {
        try ensureDir(romId: romId)
        try fileManager.createDirectory(
            at: SaveStorePaths.statesDir(root: rootDirectory, key: serverData.key(for: romId)),
            withIntermediateDirectories: true
        )
        try stateData.write(
            to: SaveStorePaths.undoLoadStateURL(root: rootDirectory, key: serverData.key(for: romId)),
            options: .atomic
        )
        if let thumbnailData {
            try thumbnailData.write(
                to: SaveStorePaths.undoLoadThumbURL(root: rootDirectory, key: serverData.key(for: romId)),
                options: .atomic
            )
        } else {
            removeIfExists(SaveStorePaths.undoLoadThumbURL(root: rootDirectory, key: serverData.key(for: romId)))
        }
    }

    func readUndoLoadState(romId: Int) throws -> Data? {
        let url = SaveStorePaths.undoLoadStateURL(root: rootDirectory, key: serverData.key(for: romId))
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    func readUndoLoadThumbnail(romId: Int) throws -> Data? {
        let url = SaveStorePaths.undoLoadThumbURL(root: rootDirectory, key: serverData.key(for: romId))
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        return try Data(contentsOf: url)
    }

    func hasUndoLoad(romId: Int) -> Bool {
        fileManager.fileExists(atPath: SaveStorePaths.undoLoadStateURL(root: rootDirectory, key: serverData.key(for: romId)).path)
    }

    func clearUndoLoad(romId: Int) throws {
        removeIfExists(SaveStorePaths.undoLoadStateURL(root: rootDirectory, key: serverData.key(for: romId)))
        removeIfExists(SaveStorePaths.undoLoadThumbURL(root: rootDirectory, key: serverData.key(for: romId)))
    }

    // MARK: - Internal

    private func ensureDir(romId: Int) throws {
        try fileManager.createDirectory(
            at: SaveStorePaths.romDir(root: rootDirectory, key: serverData.key(for: romId)),
            withIntermediateDirectories: true
        )
    }

    private func copyOverwrite(from src: URL, to dst: URL) throws {
        guard fileManager.fileExists(atPath: src.path) else {
            removeIfExists(dst)
            return
        }
        removeIfExists(dst)
        try fileManager.copyItem(at: src, to: dst)
    }

    private func removeIfExists(_ url: URL) {
        if fileManager.fileExists(atPath: url.path) {
            try? fileManager.removeItem(at: url)
        }
    }
}
