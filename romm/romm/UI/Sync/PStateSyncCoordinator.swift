import Foundation

/// Save-state sync for one ROM, shared by the pre-launch pull, the push after
/// a session save and the manual sync.
protocol PStateSyncCoordinator {
    /// `scope` is the core this device plays the ROM with (see
    /// `StateCoreScope`), nil when unknown.
    func syncStates(romId: Int, mode: StateSyncCoordinator.Mode, scope: StateCoreScope?) async -> [StateSyncCoordinator.SlotOutcome]
    func syncSlot(romId: Int, slot: Int, scope: StateCoreScope) async -> StateSyncCoordinator.SlotOutcome
    func statusSummary(romId: Int, scope: StateCoreScope?) async -> StateSyncCoordinator.StateSyncStatus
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

    func syncStates(romId: Int, mode: StateSyncCoordinator.Mode, scope: StateCoreScope?) async -> [StateSyncCoordinator.SlotOutcome] {
        await coordinator().syncStates(romId: romId, mode: mode, scope: scope)
    }

    func syncSlot(romId: Int, slot: Int, scope: StateCoreScope) async -> StateSyncCoordinator.SlotOutcome {
        await coordinator().syncSlot(romId: romId, slot: slot, scope: scope)
    }

    func statusSummary(romId: Int, scope: StateCoreScope?) async -> StateSyncCoordinator.StateSyncStatus {
        await coordinator().statusSummary(romId: romId, scope: scope)
    }

    private func coordinator() async -> PStateSyncCoordinator {
        await syncDevice.snapshotSyncAvailable() ? snapshots : legacy
    }
}
