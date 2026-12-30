import Foundation

protocol PSaveStore {
    /// Every ROM this store holds something for.
    ///
    /// Sync negotiation is server-wide rather than per ROM, so a caller has to
    /// be able to report the whole local library in one request; every other
    /// read here needs a ROM id it does not yet know.
    func listRomIds() throws -> [Int]

    func readBattery(romId: Int) throws -> Data?
    func writeBattery(romId: Int, data: Data) throws
    func batteryModifiedAt(romId: Int) -> Date?
    func setBatteryModifiedAt(romId: Int, date: Date) throws

    /// Content hash of the last battery save the server is known to hold.
    /// Only written after a confirmed transfer or an identical server copy.
    func confirmedBatteryHash(romId: Int) throws -> String?
    func confirmBattery(romId: Int, contentHash: String) throws

    /// Snapshots `data` into this ROM's backups folder before a battery
    /// conflict resolution overwrites something, pruning down to the newest
    /// `BatteryBackupNaming.keepCount`. Throws on a write failure, so a caller
    /// can abort the resolution instead of overwriting without a safety copy.
    func backupBattery(romId: Int, data: Data, origin: BatteryBackupOrigin) throws
    /// Newest first.
    func listBatteryBackups(romId: Int) throws -> [BatteryBackup]
    func readBatteryBackup(romId: Int, fileName: String) throws -> Data

    /// True while the player still has to decide whether this device's battery
    /// or the server's is kept. Until then neither may replace the other.
    func isBatteryUndecided(romId: Int) -> Bool
    func setBatteryUndecided(romId: Int, _ isUndecided: Bool) throws
    /// When the player last chose the server's battery. A core file from
    /// before that is what they decided against.
    func batteryChosenAt(romId: Int) -> Date?
    func markBatteryChosen(romId: Int) throws

    func listStates(romId: Int) throws -> [SaveStateEntry]
    func readState(romId: Int, slot: Int) throws -> Data?
    func writeState(romId: Int, slot: Int, data: Data) throws
    func deleteState(romId: Int, slot: Int) throws
    func stateModifiedAt(romId: Int, slot: Int) -> Date?
    func setStateModifiedAt(romId: Int, slot: Int, date: Date) throws

    // Provenance: whether the slot's bytes came from another emulator. The
    // mark sits next to the state, so `writeState` clears it and Undo Save
    // carries it along with the bytes.
    func markStateFromOtherEmulator(romId: Int, slot: Int) throws
    func isStateFromOtherEmulator(romId: Int, slot: Int) -> Bool

    func readThumbnail(romId: Int, slot: Int) throws -> Data?
    func writeThumbnail(romId: Int, slot: Int, data: Data) throws
    func deleteThumbnail(romId: Int, slot: Int) throws

    // Sync baseline: what this device last agreed with the server about a
    // slot, see StateSyncBaseline/StateSyncDecision.
    func readStateBaseline(romId: Int, slot: Int) throws -> StateSyncBaseline?
    func writeStateBaseline(romId: Int, slot: Int, baseline: StateSyncBaseline) throws

    // Undo Save: snapshot existing slot before overwrite
    func backupSlotForUndoSave(romId: Int, slot: Int) throws
    func restoreSlotFromUndoSave(romId: Int, slot: Int) throws -> Bool
    func hasUndoSave(romId: Int, slot: Int) -> Bool

    // Undo Load: snapshot running emulator before loading another slot
    func writeUndoLoadSnapshot(romId: Int, stateData: Data, thumbnailData: Data?) throws
    func readUndoLoadState(romId: Int) throws -> Data?
    func readUndoLoadThumbnail(romId: Int) throws -> Data?
    func hasUndoLoad(romId: Int) -> Bool
    func clearUndoLoad(romId: Int) throws
}

extension PSaveStore {
    /// False whenever it cannot be told for sure.
    func isBatteryOnServer(romId: Int) -> Bool {
        guard let data = try? readBattery(romId: romId),
              let confirmed = try? confirmedBatteryHash(romId: romId) else { return false }
        return SaveContentHash.of(data) == confirmed
    }

    /// For a server copy that is reported rather than transferred.
    func confirmBatteryIfIdentical(romId: Int, serverContentHash: String?) {
        guard let serverContentHash, let data = try? readBattery(romId: romId),
              SaveContentHash.of(data) == serverContentHash else { return }
        try? confirmBattery(romId: romId, contentHash: serverContentHash)
    }
}
