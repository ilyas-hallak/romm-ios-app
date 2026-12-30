import Foundation

protocol PRestoreBatteryBackupUseCase {
    func execute(romId: Int, backup: BatteryBackup) throws
}

/// Puts a set aside battery save back in place. The save it replaces is set
/// aside in turn, and the server's stays as it is until the player decides.
final class RestoreBatteryBackupUseCase: PRestoreBatteryBackupUseCase {
    private let saveStore: PSaveStore

    init(saveStore: PSaveStore) {
        self.saveStore = saveStore
    }

    func execute(romId: Int, backup: BatteryBackup) throws {
        // Read first: setting the current save aside can prune this backup.
        let restored = try saveStore.readBatteryBackup(romId: romId, fileName: backup.fileName)
        let current = try saveStore.readBattery(romId: romId)
        guard current != restored else { return }
        if let current, !BatterySaveBlank.isBlank(current) {
            try saveStore.backupBattery(romId: romId, data: current, origin: .local)
        }
        try saveStore.setBatteryUndecided(romId: romId, true)
        try saveStore.writeBattery(romId: romId, data: restored)
    }
}
