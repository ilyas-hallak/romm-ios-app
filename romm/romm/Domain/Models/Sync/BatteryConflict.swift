import Foundation

/// A ROM's battery conflict in a negotiate plan, and whether the player has to
/// be asked about it. The one place that decides this, for a game start, the
/// push after playing and "Sync Now" alike.
struct BatteryConflict {
    /// RomM's wording when a synced save was played on elsewhere. It is free
    /// text, so anything else is left to the player.
    private static let bothSidesChanged = "Both sides changed since last sync"

    let reason: String?
    /// The newest save the server has, which can be in another slot.
    let newest: SyncOperationSchema?
    /// True when nothing on this device would be lost by taking `newest`.
    let mayTakeServer: Bool

    /// `operations` are those of this ROM. `nil` when they hold no conflict.
    init?(in operations: [SyncOperationSchema], romId: Int, saveStore: PSaveStore) {
        let saves = operations.filter { $0.romId == romId && $0.fileName?.hasSuffix(".state") != true }
        guard let conflict = saves.first(where: {
            $0.action == .conflict && ($0.slot == nil || $0.slot == SaveSlot.battery)
        }) else { return nil }
        reason = conflict.reason
        newest = saves
            .filter { $0.saveId != nil && ($0.action == .conflict || ($0.action == .download && $0.slot != nil)) }
            .max { ($0.serverUpdatedAt ?? .distantPast) < ($1.serverUpdatedAt ?? .distantPast) }
        guard let newest else {
            mayTakeServer = false
            return
        }
        let isSynced = saveStore.isBatteryOnServer(romId: romId) && conflict.reason == Self.bothSidesChanged
        mayTakeServer = BatteryLocalBattery.isBlankOrMissing(in: saveStore, romId: romId)
            || (isSynced && Self.isNewer(newest, than: saveStore.batteryModifiedAt(romId: romId)))
    }

    /// The save here can stem from another slot, with an older one in conflict.
    private static func isNewer(_ save: SyncOperationSchema, than localDate: Date?) -> Bool {
        guard let serverDate = save.serverUpdatedAt, let localDate else { return false }
        return serverDate > localDate
    }
}
