import Foundation

protocol PGetLocalDataSummaryUseCase {
    func execute() throws -> LocalDataSummary
}

/// Counts the downloaded ROMs and the games whose saves may not be on the
/// server yet.
///
/// Judged from local bookkeeping, without asking the server. Whatever cannot
/// be told for sure counts as unsynced: deleting is final, a needless warning
/// is not.
final class GetLocalDataSummaryUseCase: PGetLocalDataSummaryUseCase {
    private let localROMRepository: PLocalROMRepository
    private let saveStore: PSaveStore
    private let serverData: PServerDataScope

    init(localROMRepository: PLocalROMRepository, saveStore: PSaveStore, serverData: PServerDataScope) {
        self.localROMRepository = localROMRepository
        self.saveStore = saveStore
        self.serverData = serverData
    }

    func execute() throws -> LocalDataSummary {
        let roms = try localROMRepository.getAllDownloadedROMs()
        let unsynced = Set(try saveStore.listRomIds().filter(hasUnsyncedSaves))
            .union(roms.filter(hasUncollectedCoreSave).map(\.id))
        return LocalDataSummary(
            downloadedROMCount: roms.count,
            downloadedBytes: roms.reduce(0) { $0 + $1.totalSizeBytes },
            gamesWithUnsyncedSaves: unsynced.count
        )
    }

    private func hasUnsyncedSaves(romId: Int) -> Bool {
        do {
            let hasBattery = try !BatterySaveBlank.isBlank(orMissing: saveStore.readBattery(romId: romId))
            let states = try saveStore.listStates(romId: romId)
            guard hasBattery || !states.isEmpty else { return false }
            guard serverData.canSync(romId: romId) else { return true }
            if hasBattery, !saveStore.isBatteryOnServer(romId: romId) { return true }
            return try states.contains { try !isOnServer(romId: romId, slot: $0.slot) }
        } catch {
            return true
        }
    }

    private func isOnServer(romId: Int, slot: Int) throws -> Bool {
        guard let baseline = try saveStore.readStateBaseline(romId: romId, slot: slot),
              let data = try saveStore.readState(romId: romId, slot: slot) else { return false }
        return SaveContentHash.of(data) == baseline.contentHash
    }

    /// After a crash the core's own file next to the ROM can be ahead of the
    /// save store until the next start (see `CoreBatteryFile`), and it goes
    /// with the ROM.
    private func hasUncollectedCoreSave(_ rom: DownloadedROM) -> Bool {
        guard let coreSaves = try? localROMRepository.coreSaves(of: rom) else { return true }
        return coreSaves.contains { coreSave in
            guard !BatterySaveBlank.isBlank(coreSave.data) else { return false }
            guard let stored = try? saveStore.readBattery(romId: rom.id),
                  let storedAt = saveStore.batteryModifiedAt(romId: rom.id) else { return true }
            // The core may have been handed a trimmed copy of the stored save.
            return !stored.starts(with: coreSave.data) && coreSave.modifiedAt > storedAt
        }
    }
}
