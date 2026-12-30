import Foundation

/// Orchestrates cloud sync of battery/state files against the RomM server for
/// a single emulator session. Lives at the Session layer (not as a UseCase) so
/// it can compose the individual sync UseCases without violating the
/// "no UseCase-inside-UseCase" rule.
@MainActor
final class CloudSaveSyncService {

    private let logger = Logger.sync

    struct Config {
        let romId: Int
        /// Server-side `emulator` tag used to group saves/states. Examples:
        /// "delta-ios" for DeltaCore, "libretro-pcsx-rearmed" for Libretro PSX.
        let emulator: String
        /// File-stem used for battery uploads. Web frontend identifies battery
        /// saves by filename; keep this stable across uploads for the same ROM.
        let batteryFileName: String
        /// Gates the GBA RTC footer trim on download; nil (unknown) never trims.
        let platformSlug: String?

        init(romId: Int, emulator: String, batteryFileName: String, platformSlug: String? = nil) {
            self.romId = romId
            self.emulator = emulator
            self.batteryFileName = batteryFileName
            self.platformSlug = platformSlug
        }
    }

    private let config: Config
    private let saveStore: PSaveStore
    private let uploadSaveUseCase: PUploadSaveUseCase
    private let updateSaveUseCase: PUpdateSaveUseCase
    private let settings: PCloudSaveSyncSettings
    private let recordSyncUseCase: PRecordSyncUseCase
    private let recordRunUseCase: PRecordSaveSyncRunUseCase
    private let apiClient: PRommAPIClient
    private let syncDevice: PSyncDeviceRepository
    private let serverData: PServerDataScope
    private let matchLocalGamesUseCase: PMatchLocalGamesUseCase?

    /// The last state push. Each one waits for the one before, since two
    /// slots saved seconds apart would otherwise both build on the same
    /// snapshot and the second would come back as a branch.
    private var lastStatePush: Task<Void, Never>?
    /// Routes every state slot through the same decision logic `SaveSyncRunner`
    /// uses, so the two never grow different ideas of "changed".
    private let stateSyncCoordinator: PStateSyncCoordinator
    /// Runs the download/trim/write/confirm chain this service shares with
    /// `SaveSyncRunner` and `BatteryConflictResolver` (see issue #212).
    private let batteryDownloadChain: BatteryDownloadChain
    /// Stands in for the server's plan where there is none.
    private let unplannedBatteryCheck: UnplannedBatteryCheck

    init(
        config: Config,
        saveStore: PSaveStore,
        listSavesUseCase: PListServerSavesUseCase,
        uploadSaveUseCase: PUploadSaveUseCase,
        updateSaveUseCase: PUpdateSaveUseCase,
        downloadSaveUseCase: PDownloadSaveUseCase,
        confirmSaveDownloadUseCase: PConfirmSaveDownloadUseCase,
        listStatesUseCase: PListServerStatesUseCase,
        uploadStateUseCase: PUploadStateUseCase,
        updateStateUseCase: PUpdateStateUseCase,
        downloadStateUseCase: PDownloadStateUseCase,
        stateSyncCoordinator: PStateSyncCoordinator? = nil,
        settings: PCloudSaveSyncSettings = CloudSaveSyncSettings.shared,
        recordSyncUseCase: PRecordSyncUseCase? = nil,
        recordRunUseCase: PRecordSaveSyncRunUseCase? = nil,
        apiClient: PRommAPIClient,
        syncDevice: PSyncDeviceRepository,
        serverData: PServerDataScope = SingleServerDataScope(),
        matchLocalGamesUseCase: PMatchLocalGamesUseCase? = nil
    ) {
        self.config = config
        self.saveStore = saveStore
        self.uploadSaveUseCase = uploadSaveUseCase
        self.updateSaveUseCase = updateSaveUseCase
        self.settings = settings
        self.recordSyncUseCase = recordSyncUseCase ?? RecordSyncUseCase(store: CloudSaveSyncSettings.shared)
        self.recordRunUseCase = recordRunUseCase ?? RecordSaveSyncRunUseCase(store: CloudSaveSyncSettings.shared)
        self.apiClient = apiClient
        self.syncDevice = syncDevice
        self.serverData = serverData
        self.matchLocalGamesUseCase = matchLocalGamesUseCase
        self.stateSyncCoordinator = stateSyncCoordinator ?? StateSyncCoordinator(
            saveStore: saveStore,
            listStatesUseCase: listStatesUseCase,
            uploadStateUseCase: uploadStateUseCase,
            updateStateUseCase: updateStateUseCase,
            downloadStateUseCase: downloadStateUseCase
        )
        self.batteryDownloadChain = BatteryDownloadChain(
            saveStore: saveStore,
            downloadSaveUseCase: downloadSaveUseCase,
            confirmSaveDownloadUseCase: confirmSaveDownloadUseCase
        )
        self.unplannedBatteryCheck = UnplannedBatteryCheck(
            saveStore: saveStore,
            listSavesUseCase: listSavesUseCase,
            downloadSaveUseCase: downloadSaveUseCase
        )
    }

    var isEnabled: Bool { settings.isEnabled }

    // MARK: - Pull (download newer-than-local before emulator starts)

    /// Pulls saves/states newer than the local copy before the emulator starts.
    ///
    /// On RomM 5.0+ (issue #48) this first registers a device and runs a
    /// `negotiate` round: the server returns an explicit plan so we only touch
    /// what actually changed instead of blind-listing everything. States stay
    /// on the proven list-based pull as the authority; a successful negotiate
    /// owns the battery decision, otherwise the two saves are compared here.
    /// Errors are swallowed and logged so a failed pull never blocks launch.
    /// An unreachable server is skipped up front, since each of the calls
    /// below would otherwise hold the launch until it times out.
    func pullBeforeLaunch() async {
        guard isEnabled else { return }
        guard await apiClient.isServerReachable() else {
            logger.info("Server not reachable, starting without a pull")
            return
        }
        await matchLocalGamesUseCase?.execute()
        guard serverData.canSync(romId: config.romId) else {
            logger.info("Saves of ROM \(config.romId) are not assigned to this server, starting without a pull")
            return
        }
        if saveStore.isBatteryUndecided(romId: config.romId) {
            logger.info("Battery of ROM \(config.romId) is still undecided, starting without pulling it")
            recordPushRun(conflicts: 1)
        } else if await !tryNegotiatedPull() {
            await pullBatteryWithoutPlan()
        }
        await pullStates()
        guard !saveStore.isBatteryUndecided(romId: config.romId) else { return }
        recordSyncUseCase.execute(romId: config.romId, trigger: .automatic)
    }

    // MARK: - Negotiated pull (RomM 5.0+)

    /// Registers a device and negotiates a sync plan for this ROM. Returns
    /// `true` when negotiate succeeded (so the caller does not compare the
    /// saves itself), `false` on an old server or any error.
    private func tryNegotiatedPull() async -> Bool {
        guard let deviceId = await syncDevice.deviceId() else { return false }
        let localStates = buildClientStates()
        let localHashByFile = Dictionary(localStates.map { ($0.fileName, $0.contentHash) },
                                         uniquingKeysWith: { a, _ in a })
        do {
            let response = try await apiClient.negotiateSync(
                SyncNegotiateRequest(deviceId: deviceId, saves: localStates, romIds: [config.romId])
            )
            logger.info("Negotiate ok: \(response.operations.count) ops "
                + "(down=\(response.totalDownload ?? 0) up=\(response.totalUpload ?? 0) "
                + "conflict=\(response.totalConflict ?? 0) noop=\(response.totalNoOp ?? 0))")
            // negotiate is global (ops span every ROM); only log/act on ours.
            for op in response.operations where op.romId == config.romId {
                saveStore.confirmBatteryIfIdentical(romId: config.romId, serverContentHash: op.serverContentHash)
                let hashNote: String
                if let file = op.fileName, let mine = localHashByFile[file], let theirs = op.serverContentHash {
                    hashNote = (mine == theirs) ? " hash=match" : " hash=differ"
                } else {
                    hashNote = ""
                }
                logger.debug("  op \(op.action.rawValue) file=\(op.fileName ?? "?") slot=\(op.slot ?? "-") reason=\(op.reason ?? "-")\(hashNote)")
            }
            // Issue #208: a save uploaded through the web UI (or any other
            // client) can land under a different slot, e.g. "autosave". The
            // winning candidate across every non-null, non-state slot of this
            // ROM is the one applied to the local battery.
            if let conflict = BatteryConflict(in: response.operations, romId: config.romId, saveStore: saveStore) {
                await settle(conflict)
                return true
            }
            let downloadCandidates = response.operations.filter {
                $0.action == .download && $0.romId == config.romId && $0.slot != nil
                    && $0.fileName?.hasSuffix(".state") != true
            }
            if let winner = BatteryDownloadPicker.pickNewest(downloadCandidates, updatedAt: { $0.serverUpdatedAt }) {
                await applyDownload(winner)
            }
            return true
        } catch {
            logger.warning("Negotiate failed, using full sync: \(error.localizedDescription)")
            return false
        }
    }

    /// Snapshot of everything we hold locally for this ROM, with a content hash
    /// so the server can tell what actually changed.
    private func buildClientStates() -> [ClientSaveState] {
        var result: [ClientSaveState] = []

        if let battery = try? saveStore.readBattery(romId: config.romId), !battery.isEmpty {
            result.append(batteryClientState(data: battery))
        }

        let entries = (try? saveStore.listStates(romId: config.romId)) ?? []
        for entry in entries {
            guard let data = try? saveStore.readState(romId: config.romId, slot: entry.slot),
                  !data.isEmpty else { continue }
            result.append(ClientSaveState(
                romId: config.romId,
                fileName: StateSlots.fileName(slot: entry.slot),
                slot: String(entry.slot),
                emulator: config.emulator,
                contentHash: SaveContentHash.of(data),
                updatedAt: entry.modifiedAt,
                fileSizeBytes: data.count
            ))
        }
        return result
    }

    /// The one battery operation for this ROM. There is no unique constraint on
    /// (rom_id, slot) server-side, so more than one can come back; the exact
    /// filename match wins, else the first, so the pick does not depend on the
    /// order alone. A `nil` slot is a row from before slots existed.
    private func pickBatteryOperation(in operations: [SyncOperationSchema]) -> SyncOperationSchema? {
        let candidates = operations.filter { op in
            op.romId == config.romId && op.fileName.map { !$0.hasSuffix(".state") } == true
                && (op.slot == nil || op.slot == SaveSlot.battery)
        }
        return candidates.first(where: { $0.fileName == config.batteryFileName }) ?? candidates.first
    }

    /// Negotiate payload entry for the battery file. Shared by the pre-launch
    /// snapshot and the end-of-session push, which hands in the bytes it just
    /// flushed to disk instead of re-reading them.
    private func batteryClientState(data: Data) -> ClientSaveState {
        ClientSaveState(
            romId: config.romId,
            fileName: config.batteryFileName,
            slot: SaveSlot.battery,
            emulator: config.emulator,
            contentHash: SaveContentHash.of(data),
            updatedAt: saveStore.batteryModifiedAt(romId: config.romId) ?? Date(timeIntervalSince1970: 0),
            fileSizeBytes: data.count
        )
    }

    /// Applies a single `download` operation, already picked as the newest
    /// candidate across this ROM's slots by `tryNegotiatedPull`. States are
    /// intentionally left to `pullStates()` (its slot mapping is proven and
    /// the save/state id namespaces are ambiguous over negotiate), so only
    /// battery/save downloads are handled here.
    private func applyDownload(_ op: SyncOperationSchema) async {
        guard let saveId = op.saveId else { return }
        let localMTime = saveStore.batteryModifiedAt(romId: config.romId)
        let localIsBlank = BatteryLocalBattery.isBlankOrMissing(in: saveStore, romId: config.romId)
        guard BatteryDownloadDecision.shouldApply(
            candidateUpdatedAt: op.serverUpdatedAt, localModifiedAt: localMTime, localIsBlank: localIsBlank
        ) else { return }
        do {
            let deviceId = await syncDevice.deviceId()
            let result = try await batteryDownloadChain.apply(
                romId: config.romId, saveId: saveId, deviceId: deviceId,
                serverUpdatedAt: op.serverUpdatedAt, platformSlug: config.platformSlug
            ) { trimmed in
                BatteryDownloadDecision.mayReplaceLocal(downloaded: trimmed, localIsBlank: localIsBlank)
            }
            if result.wrote {
                logger.info("Negotiate down: battery (\(result.data.count) bytes)")
            } else {
                logger.info("Negotiate down: candidate battery is blank, keeping the local save")
            }
        } catch {
            logger.error("Negotiate battery download failed (id=\(saveId)): \(error.localizedDescription)")
        }
    }

    /// Takes the server's save when that loses nothing. Otherwise the local one
    /// is played and held back until the player has chosen. `OfflineSaveGate`
    /// asks before the start, so this is only left with what it could not see.
    private func settle(_ conflict: BatteryConflict) async {
        guard conflict.mayTakeServer, let newest = conflict.newest, let saveId = newest.saveId else {
            holdBack(reason: conflict.reason)
            return
        }
        let localIsBlank = BatteryLocalBattery.isBlankOrMissing(in: saveStore, romId: config.romId)
        do {
            let result = try await batteryDownloadChain.apply(
                romId: config.romId, saveId: saveId, deviceId: await syncDevice.deviceId(),
                serverUpdatedAt: newest.serverUpdatedAt, platformSlug: config.platformSlug
            ) { BatteryDownloadDecision.mayReplaceLocal(downloaded: $0, localIsBlank: localIsBlank) }
            // The core's file can carry a newer date than the server's save.
            if result.wrote { try saveStore.markBatteryChosen(romId: config.romId) }
            logger.info("Conflict settled: \(result.wrote ? "took the server's save" : "server save is blank, kept the local one")")
        } catch {
            logger.error("Conflict could not be settled (id=\(saveId)): \(error.localizedDescription)")
            holdBack(reason: conflict.reason)
        }
    }

    private func holdBack(reason: String?) {
        logger.warning("Battery conflict left to the player (\(reason ?? "-"))")
        do {
            try saveStore.setBatteryUndecided(romId: config.romId, true)
        } catch {
            logger.error("Battery conflict could not be marked: \(error.localizedDescription)")
        }
        recordPushRun(conflicts: 1)
    }

    private func pullBatteryWithoutPlan() async {
        do {
            let local = try saveStore.readBattery(romId: config.romId)
            let result = try await unplannedBatteryCheck.run(
                romId: config.romId, local: local, platformSlug: config.platformSlug
            )
            guard let save = result.save else { return }
            switch result.verdict {
            case .identical: confirmBattery(local)
            case .keepLocal: logger.info("Battery pull: nothing on the server to take")
            case .ask: holdBack(reason: BatteryConflict.differentSaves)
            case .takeServer: try await takeServerBattery(save)
            }
        } catch {
            logger.error("Battery pull failed: \(error.localizedDescription)")
        }
    }

    private func takeServerBattery(_ save: SaveSchema) async throws {
        let localIsBlank = BatteryLocalBattery.isBlankOrMissing(in: saveStore, romId: config.romId)
        let result = try await batteryDownloadChain.apply(
            romId: config.romId, saveId: save.id, deviceId: await syncDevice.deviceId(),
            serverUpdatedAt: save.updatedAt, platformSlug: config.platformSlug
        ) { BatteryDownloadDecision.mayReplaceLocal(downloaded: $0, localIsBlank: localIsBlank) }
        // The core's file can carry a newer date than the server's save.
        if result.wrote { try saveStore.markBatteryChosen(romId: config.romId) }
        logger.info("Battery pulled (\(result.data.count) bytes)")
    }

    private func confirmBattery(_ data: Data?) {
        guard let data else { return }
        try? saveStore.confirmBattery(romId: config.romId, contentHash: SaveContentHash.of(data))
    }

    private func pullStates() async {
        let outcomes = await stateSyncCoordinator.syncStates(romId: config.romId, mode: .pullOnly, emulator: config.emulator)
        for outcome in outcomes {
            switch outcome {
            case .downloaded:
                logger.info("State pulled")
            case .failed(let message):
                logger.error(message)
            case .uploaded, .skipped, .recordedBaseline, .heldBySyncChannel, .keptAsBranch:
                break
            }
        }
    }

    // MARK: - Push (fire-and-forget after local write)

    func pushBattery(data: Data) {
        guard isEnabled, serverData.canSync(romId: config.romId) else { return }
        Task { await self.pushBatteryAsync(data: data) }
    }

    /// Does the actual battery upload/update `pushBattery` fires and forgets.
    /// Split out, and awaitable, so it can be driven directly (e.g. by tests)
    /// instead of only observed indirectly through its side effects.
    ///
    /// Lets the server's `negotiate` verdict decide what to do with the just
    /// flushed bytes, the same way the pre-launch pull does, instead of the
    /// client comparing timestamps itself. Without a device id, or when
    /// negotiate fails (old server, offline), the two saves are compared here.
    func pushBatteryAsync(data: Data) async {
        guard !BatterySaveBlank.isBlank(data) else {
            logger.info("Battery push skipped: local save is blank")
            return
        }
        guard !saveStore.isBatteryUndecided(romId: config.romId) else {
            logger.info("Battery push skipped: the player still has to decide which save to keep")
            recordPushRun(conflicts: 1)
            return
        }
        guard let deviceId = await syncDevice.deviceId() else {
            await pushBatteryWithoutPlan(data: data)
            return
        }
        let response: SyncNegotiateResponse
        do {
            response = try await apiClient.negotiateSync(SyncNegotiateRequest(
                deviceId: deviceId,
                saves: [batteryClientState(data: data)],
                romIds: [config.romId]
            ))
        } catch {
            logger.warning("Negotiate failed at push, falling back: \(error.localizedDescription)")
            await pushBatteryWithoutPlan(data: data)
            return
        }
        guard let operation = pickBatteryOperation(in: response.operations) else {
            logger.info("Battery push: negotiate named no verdict for this ROM")
            return
        }
        if let conflict = BatteryConflict(in: response.operations, romId: config.romId, saveStore: saveStore),
           !conflict.mayTakeServer {
            holdBack(reason: conflict.reason)
            return
        }
        await applyBatteryPush(operation, data: data, deviceId: deviceId)
    }

    /// Acts on the negotiate verdict for the battery file.
    private func applyBatteryPush(_ operation: SyncOperationSchema, data: Data, deviceId: String) async {
        switch operation.action {
        case .noOp:
            saveStore.confirmBatteryIfIdentical(romId: config.romId, serverContentHash: operation.serverContentHash)
            logger.info("Battery unchanged, push skipped")
        case .upload:
            await uploadBattery(data: data, deviceId: deviceId, serverId: operation.saveId)
        case .conflict:
            // Nothing new here, the next start takes the server's save.
            logger.warning("Battery push skipped: negotiate reported a conflict (\(operation.reason ?? "-"))")
            recordPushRun(conflicts: 1)
        case .download:
            // The server holds a newer save; the next launch's pull picks it up.
            logger.info("Battery push skipped: server save is newer, next launch pulls it")
        case .unknown:
            logger.warning("Battery push skipped: unrecognized negotiate action")
        }
    }

    /// `serverId` set means there is an existing server row to update in
    /// place; nil means upload a fresh one. Shared by the push with and without
    /// a plan, which only differ in how they arrive at `serverId`.
    private func uploadBattery(data: Data, deviceId: String?, serverId: Int?, fileName: String? = nil) async {
        // Getting here can take a request that ran into its timeout.
        guard serverData.canSync(romId: config.romId) else {
            logger.info("Battery push skipped: another server was signed in to")
            return
        }
        guard !saveStore.isBatteryUndecided(romId: config.romId) else { return }
        do {
            let result = try await writeBattery(
                data: data, deviceId: deviceId, serverId: serverId, fileName: fileName ?? config.batteryFileName
            )
            confirmBattery(data)
            recordAutoSync()
            recordPushRun(uploaded: 1)
            logger.info("Battery pushed id=\(result.id)")
        } catch APIClientError.conflict {
            // The slot moved since our last sync. Nothing to recover here,
            // the next negotiate/pull will pick up the current state.
            logger.warning("Battery push skipped: slot moved on the server (conflict)")
            recordPushRun(conflicts: 1)
        } catch {
            logger.error("Battery push failed: \(error.localizedDescription)")
            recordPushRun(failed: 1)
        }
    }

    private func writeBattery(data: Data, deviceId: String?, serverId: Int?, fileName: String) async throws -> SaveSchema {
        guard let serverId else { return try await createBattery(data: data, deviceId: deviceId) }
        do {
            return try await updateSaveUseCase.execute(
                id: serverId,
                emulator: config.emulator,
                deviceId: deviceId,
                fileName: fileName,
                fileData: data,
                screenshotData: nil
            )
        } catch APIClientError.conflict {
            // RomM 5.5+ freezes a row a sync channel holds, for example once
            // the web player saved this game. A new version joins the channel
            // instead, and its upload guard still catches a real conflict.
            logger.info("Save \(serverId) is held by a sync channel, uploading a new version")
            return try await createBattery(data: data, deviceId: deviceId)
        }
    }

    private func createBattery(data: Data, deviceId: String?) async throws -> SaveSchema {
        try await uploadSaveUseCase.execute(
            romId: config.romId,
            emulator: config.emulator,
            slot: SaveSlot.battery,
            deviceId: deviceId,
            sessionId: nil,
            autocleanup: true,
            // No `overwrite`: nothing here established that this device
            // wins, so the server's guard is the only thing stopping a
            // blind clobber of a row another device just wrote.
            overwrite: nil,
            fileName: config.batteryFileName,
            fileData: data,
            screenshotData: nil
        )
    }

    /// `PUT` has no conflict guard, and an old server's `POST` replaces a save
    /// of the same name, so what is up there is always looked at first. That
    /// leaves the gap between the look and the request that follows it.
    private func pushBatteryWithoutPlan(data: Data) async {
        let result: UnplannedBatteryCheck.Result
        do {
            result = try await unplannedBatteryCheck.run(
                romId: config.romId, local: data, platformSlug: config.platformSlug
            )
        } catch {
            logger.warning("Battery push skipped: could not check the server's save (\(error.localizedDescription))")
            recordPushRun(failed: 1)
            return
        }
        switch result.verdict {
        case .identical: confirmBattery(data)
        case .takeServer: logger.info("Battery push skipped: server save is newer, next launch pulls it")
        case .ask: holdBack(reason: BatteryConflict.differentSaves)
        case .keepLocal:
            // Another slot belongs to someone else, like the web player.
            let own = result.save.flatMap { $0.slot == nil || $0.slot == SaveSlot.battery ? $0 : nil }
            // RomM 4.7 and older write to the name they are given, not to the row's.
            await uploadBattery(
                data: data, deviceId: await syncDevice.deviceId(), serverId: own?.id, fileName: own?.fileName
            )
        }
    }

    /// The state (and thumbnail, if captured) is already written to disk by
    /// the caller before this is invoked, so this only has to trigger a sync
    /// for the slot; the coordinator re-reads it from disk itself.
    func pushState(slot: Int) {
        guard isEnabled, serverData.canSync(romId: config.romId) else { return }
        let previous = lastStatePush
        lastStatePush = Task {
            await previous?.value
            await self.pushStateAsync(slot: slot)
        }
    }

    /// Does the actual state sync `pushState` fires and forgets. Split out,
    /// and awaitable, so it can be driven directly (e.g. by tests) instead of
    /// only observed indirectly through its side effects.
    func pushStateAsync(slot: Int) async {
        let outcome = await stateSyncCoordinator.syncSlot(romId: config.romId, slot: slot, emulator: config.emulator)
        switch outcome {
        case .uploaded, .downloaded:
            recordAutoSync()
            recordPushRun(uploaded: 1)
            logger.info("State slot \(slot) synced")
        case .heldBySyncChannel:
            recordPushRun(failed: 1, reason: StateSyncCoordinator.heldBySyncChannelReason)
        case .keptAsBranch:
            recordPushRun(failed: 1, reason: StateSyncCoordinator.keptAsBranchReason)
        case .failed(let message):
            logger.error(message)
            recordPushRun(failed: 1)
        case .skipped, .recordedBaseline:
            break
        }
    }

    private func recordAutoSync() { recordSyncUseCase.execute(romId: config.romId, trigger: .automatic) }

    /// The account badge only reads recorded runs, so every push is recorded as
    /// one: a failed push shows up, and the next good push clears it again.
    private func recordPushRun(uploaded: Int = 0, conflicts: Int = 0, failed: Int = 0, reason: String? = nil) {
        recordRunUseCase.execute(SaveSyncOutcome(
            date: Date(), uploaded: uploaded, downloaded: 0, conflicts: conflicts, failed: failed, failureReason: reason
        ))
    }
}
