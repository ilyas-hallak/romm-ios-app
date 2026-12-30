import Foundation

/// A ROM's battery conflict in a negotiate plan, and whether the player has to
/// be asked about it. The one place that decides this, for a game start, the
/// push after playing and "Sync Now" alike.
struct BatteryConflict {
    /// RomM's wording when a synced save was played on elsewhere. It is free
    /// text, so anything else is left to the player.
    private static let bothSidesChanged = "Both sides changed since last sync"

    /// RomM's wordings that prove it has had the save on this device.
    private static let serverHadLocalSave: Set<String> = [
        "The channel moved on from the client's version",
        "Client holds a version removed on the server"
    ]

    static let differentSaves = String(
        localized: "This device and the server have different saves. Choose which one to keep."
    )

    let reason: String?
    /// The newest save the server has, which can be in another slot.
    let newest: SyncOperationSchema?
    /// True when nothing on this device would be lost by taking `newest`.
    let mayTakeServer: Bool

    /// `nil` when the plan holds no conflict for this ROM.
    init?(in operations: [SyncOperationSchema], romId: Int, saveStore: PSaveStore) {
        let saves = operations.filter { $0.romId == romId && $0.fileName?.hasSuffix(".state") != true }
        let battery = saves.filter { $0.slot == nil || $0.slot == SaveSlot.battery }
        let downloads = saves.filter { $0.saveId != nil && $0.action == .download && $0.slot != nil }
        let isBlank = BatteryLocalBattery.isBlankOrMissing(in: saveStore, romId: romId)
        let isSynced = saveStore.isBatteryOnServer(romId: romId)

        guard let conflict = battery.first(where: { $0.action == .conflict }) else {
            // RomM compares slot by slot, so a save made elsewhere is a plain
            // download, even when the one here has never been uploaded.
            guard !isBlank, !isSynced,
                  !battery.contains(where: { $0.reason.map(Self.serverHadLocalSave.contains) == true }),
                  let download = Self.newest(of: downloads),
                  Self.isNewer(download, than: saveStore.batteryModifiedAt(romId: romId)) else { return nil }
            reason = Self.differentSaves
            newest = download
            mayTakeServer = false
            return
        }
        reason = conflict.reason
        newest = Self.newest(of: downloads + battery.filter { $0.saveId != nil && $0.action == .conflict })
        guard let newest else {
            mayTakeServer = false
            return
        }
        // The save here can stem from another slot, with an older one in conflict.
        mayTakeServer = isBlank || (isSynced && conflict.reason == Self.bothSidesChanged
            && Self.isNewer(newest, than: saveStore.batteryModifiedAt(romId: romId)))
    }

    private static func newest(of saves: [SyncOperationSchema]) -> SyncOperationSchema? {
        BatteryDownloadPicker.pickNewest(saves, updatedAt: { $0.serverUpdatedAt })
    }

    private static func isNewer(_ save: SyncOperationSchema, than localDate: Date?) -> Bool {
        guard let serverDate = save.serverUpdatedAt, let localDate else { return false }
        return serverDate > localDate
    }
}
