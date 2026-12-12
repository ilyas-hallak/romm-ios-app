import Foundation

/// Save-state sync for one ROM, shared by the pre-launch pull, the push after
/// a session save and the manual sync.
protocol PStateSyncCoordinator {
    /// `emulator` is the running session's tag, nil outside a session.
    func syncStates(romId: Int, mode: StateSyncCoordinator.Mode, emulator: String?) async -> [StateSyncCoordinator.SlotOutcome]
    func syncSlot(romId: Int, slot: Int, emulator: String?) async -> StateSyncCoordinator.SlotOutcome
    func statusSummary(romId: Int) async -> StateSyncCoordinator.StateSyncStatus
}

/// Picks the snapshot path on RomM 5.5 and newer, the legacy states API below.
/// Decided per call, since the server can be upgraded while the app runs.
final class VersionGatedStateSyncCoordinator: PStateSyncCoordinator {
    private let legacy: PStateSyncCoordinator
    private let snapshots: PStateSyncCoordinator
    private let syncDevice: PSyncDeviceRepository

    init(legacy: PStateSyncCoordinator, snapshots: PStateSyncCoordinator, syncDevice: PSyncDeviceRepository) {
        self.legacy = legacy
        self.snapshots = snapshots
        self.syncDevice = syncDevice
    }

    func syncStates(romId: Int, mode: StateSyncCoordinator.Mode, emulator: String?) async -> [StateSyncCoordinator.SlotOutcome] {
        await coordinator().syncStates(romId: romId, mode: mode, emulator: emulator)
    }

    func syncSlot(romId: Int, slot: Int, emulator: String?) async -> StateSyncCoordinator.SlotOutcome {
        await coordinator().syncSlot(romId: romId, slot: slot, emulator: emulator)
    }

    func statusSummary(romId: Int) async -> StateSyncCoordinator.StateSyncStatus {
        await coordinator().statusSummary(romId: romId)
    }

    private func coordinator() async -> PStateSyncCoordinator {
        await syncDevice.snapshotSyncAvailable() ? snapshots : legacy
    }
}
