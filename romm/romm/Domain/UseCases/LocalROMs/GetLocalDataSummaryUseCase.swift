import Foundation

protocol PGetLocalDataSummaryUseCase {
    func execute() throws -> LocalDataSummary
}

/// Counts the downloaded ROMs and the games whose saves may not be on the
/// server yet, those of other servers and accounts included.
///
/// Judged from local bookkeeping, without asking the server. Whatever cannot
/// be told for sure counts as unsynced: deleting is final, a needless warning
/// is not.
final class GetLocalDataSummaryUseCase: PGetLocalDataSummaryUseCase {
    /// Keeps a game with several unsynced saves from being counted twice.
    private enum Game: Hashable {
        case known(path: String)
        case unknown(name: String)
    }

    private let localROMRepository: PLocalROMRepository
    private let deviceSaves: PDeviceSavesRepository
    private let serverData: PServerDataScope

    init(localROMRepository: PLocalROMRepository, deviceSaves: PDeviceSavesRepository, serverData: PServerDataScope) {
        self.localROMRepository = localROMRepository
        self.deviceSaves = deviceSaves
        self.serverData = serverData
    }

    func execute() throws -> LocalDataSummary {
        let roms = try localROMRepository.getAllDownloadedROMs()
        var summary = LocalDataSummary(
            downloadedROMCount: roms.count,
            downloadedBytes: roms.reduce(0) { $0 + $1.totalSizeBytes }
        )
        var unsynced: Set<Game> = []
        var unsyncedOfOthers: Set<Game> = []

        for accountId in try deviceSaves.accountIds() {
            let store = deviceSaves.saves(of: accountId)
            for romId in try store.listRomIds() {
                let key = ServerDataKey(accountId: accountId, romId: romId)
                let isOther = isFromOther(key)
                summary.hasSaves = true
                summary.hasSavesOfOthers = summary.hasSavesOfOthers || isOther
                guard hasUnsyncedSaves(key, in: store) else { continue }
                unsynced.insert(.known(path: key.path))
                if isOther { unsyncedOfOthers.insert(.known(path: key.path)) }
            }
        }
        for coreSave in try deviceSaves.coreSaves() {
            let isOther = !coreSave.games.isEmpty && coreSave.games.allSatisfy(isFromOther)
            summary.hasSavesOfOthers = summary.hasSavesOfOthers || isOther
            summary.hasSaves = summary.hasSaves || coreSave.data.map { !BatterySaveBlank.isBlank($0) } ?? true
            guard !isCollected(coreSave) else { continue }
            let game = coreSave.games.first.map { Game.known(path: $0.path) } ?? .unknown(name: coreSave.name)
            unsynced.insert(game)
            if isOther { unsyncedOfOthers.insert(game) }
        }
        summary.gamesWithUnsyncedSaves = unsynced.count
        summary.unsyncedGamesOfOthers = unsyncedOfOthers.count
        return summary
    }

    private func isFromOther(_ key: ServerDataKey) -> Bool {
        guard let accountId = key.accountId else {
            return serverData.visibleLegacySaveId(storedId: key.romId) == nil
        }
        return accountId != serverData.currentAccountId
    }

    private func hasUnsyncedSaves(_ key: ServerDataKey, in store: PSaveStore) -> Bool {
        let romId = key.romId
        if deviceSaves.hasWaitingSaves(key) { return true }
        do {
            let hasBattery = try !BatterySaveBlank.isBlank(orMissing: store.readBattery(romId: romId))
            let states = try store.listStates(romId: romId)
            guard hasBattery || !states.isEmpty else { return false }
            if hasNoKnownOwner(key) { return true }
            if hasBattery, !store.isBatteryOnServer(romId: romId) { return true }
            return try states.contains { try !isOnServer(romId: romId, slot: $0.slot, in: store) }
        } catch {
            return true
        }
    }

    /// Saves from before they were kept apart may stem from any server.
    private func hasNoKnownOwner(_ key: ServerDataKey) -> Bool {
        guard key.accountId == nil,
              let romId = serverData.visibleLegacySaveId(storedId: key.romId) else { return false }
        return !serverData.canSync(romId: romId)
    }

    private func isOnServer(romId: Int, slot: Int, in store: PSaveStore) throws -> Bool {
        guard let baseline = try store.readStateBaseline(romId: romId, slot: slot),
              let data = try store.readState(romId: romId, slot: slot) else { return false }
        return SaveContentHash.of(data) == baseline.contentHash
    }

    /// After a crash the core's own file can be ahead of the save store until
    /// the next start (see `CoreBatteryFile`). Otherwise the store has it, and
    /// is judged on its own.
    private func isCollected(_ coreSave: CoreSave) -> Bool {
        guard let data = coreSave.data else { return false }
        if BatterySaveBlank.isBlank(data) { return true }
        // The core may have been handed a trimmed copy of the stored save.
        let isStored = coreSave.games.contains { key in
            let stored = try? deviceSaves.saves(of: key.accountId).readBattery(romId: key.romId)
            return stored?.starts(with: data) ?? false
        }
        if isStored { return true }
        return !coreSave.games.isEmpty && coreSave.games.allSatisfy { key in
            guard let storedAt = deviceSaves.saves(of: key.accountId).batteryModifiedAt(romId: key.romId) else { return false }
            return coreSave.modifiedAt <= storedAt
        }
    }
}
