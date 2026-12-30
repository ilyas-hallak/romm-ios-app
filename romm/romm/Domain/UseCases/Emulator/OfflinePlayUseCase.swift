import Foundation

protocol POfflinePlayUseCase {
    /// Call before the game starts. Throws when the save could not be set
    /// aside, the game must not start then.
    func begin(romId: Int) throws
    /// Call whenever the game has saved.
    func recordProgress(romId: Int)
    /// Call once the game's last save is stored.
    func end(romId: Int)
}

/// Keeps a web player game that runs on this device while the server is gone
/// from getting in the way of the save the web player has on the server: the
/// player decides later which one is kept.
final class OfflinePlayUseCase: POfflinePlayUseCase {
    private let saveStore: PSaveStore
    private let logger = Logger.sync

    init(saveStore: PSaveStore) {
        self.saveStore = saveStore
    }

    func begin(romId: Int) throws {
        if let battery = try saveStore.readBattery(romId: romId), !BatterySaveBlank.isBlank(battery) {
            try saveStore.backupBattery(romId: romId, data: battery, origin: .local)
        }
        try saveStore.setBatteryUndecided(romId: romId, true)
    }

    func recordProgress(romId: Int) {
        do {
            try saveStore.setBatteryUndecided(romId: romId, true)
        } catch {
            logger.error("Offline save of ROM \(romId) could not be held back: \(error.localizedDescription)")
        }
    }

    /// Nothing to decide when the game was never saved.
    func end(romId: Int) {
        guard BatteryLocalBattery.isBlankOrMissing(in: saveStore, romId: romId)
                || saveStore.isBatteryOnServer(romId: romId) else { return }
        try? saveStore.setBatteryUndecided(romId: romId, false)
    }
}
