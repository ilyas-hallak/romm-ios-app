import Foundation

/// Syncs one ROM's save states against the server, one slot at a time,
/// through `StateSyncDecision` so `CloudSaveSyncService`'s pre-launch pull and
/// `SaveSyncRunner`'s manual, bidirectional sync never grow different ideas of
/// what counts as "changed" for a slot the last push never reached the server.
///
/// Not a UseCase: it composes several of them, and a UseCase may not call
/// another one. Lives at the same Session/UI-sync layer as the two callers.
final class StateSyncCoordinator: PStateSyncCoordinator {
    enum Mode {
        /// Before-launch pull: never uploads, only ever brings local state up
        /// to date from the server.
        case pullOnly
        /// Manual sync: both directions.
        case bidirectional
        /// Right after a local save: never downloads, the player's save wins.
        case pushOnly
    }

    enum SlotOutcome {
        case uploaded
        case downloaded
        /// Nothing changed since the last sync, both sides hold the same state.
        case inSync
        /// Left as it is although the two sides may differ.
        case skipped
        /// Content was identical on both sides; only the baseline was
        /// refreshed, nothing was transferred.
        case recordedBaseline
        /// RomM 5.5+ refuses to change a state a sync channel holds (409).
        /// Unlike saves there is no way to add a new version next to it yet.
        case heldBySyncChannel
        /// RomM 5.5+ stored the push as a branch: the channel moved while it
        /// was in flight. Nothing was overwritten, the next sync decides again.
        case keptAsBranch
        case failed(String)
    }

    static var heldBySyncChannelReason: String {
        String(localized: "Save state not synced, RomM's save sync holds it, for example after playing in the web player.")
    }

    static var keptAsBranchReason: String {
        String(localized: "Save state kept as a separate version on RomM, another device saved this game at the same time.")
    }

    /// Read-only summary of where a ROM's states stand, for a status row.
    /// Never uploads, downloads, or writes a baseline.
    ///
    /// `pending` carries one combined count rather than an upload/download
    /// split: a slot that needs its server content compared to resolve is
    /// counted here without fetching it (see `peekSlot`), so its direction
    /// is genuinely not known yet.
    enum StateSyncStatus: Equatable {
        case inSync
        case pending(count: Int)
        case unavailable
    }

    private let logger = Logger.sync
    private let saveStore: PSaveStore
    private let listStatesUseCase: PListServerStatesUseCase
    private let uploadStateUseCase: PUploadStateUseCase
    private let updateStateUseCase: PUpdateStateUseCase
    private let downloadStateUseCase: PDownloadStateUseCase

    init(
        saveStore: PSaveStore,
        listStatesUseCase: PListServerStatesUseCase,
        uploadStateUseCase: PUploadStateUseCase,
        updateStateUseCase: PUpdateStateUseCase,
        downloadStateUseCase: PDownloadStateUseCase
    ) {
        self.saveStore = saveStore
        self.listStatesUseCase = listStatesUseCase
        self.uploadStateUseCase = uploadStateUseCase
        self.updateStateUseCase = updateStateUseCase
        self.downloadStateUseCase = downloadStateUseCase
    }

    /// Syncs every slot this device or the server holds something for, for one ROM.
    /// `scope` is the core this device plays the ROM with, `nil` when unknown,
    /// which then sees every server state and uploads untagged.
    func syncStates(romId: Int, mode: Mode, scope: StateCoreScope?) async -> [SlotOutcome] {
        let localEntries = (try? saveStore.listStates(romId: romId)) ?? []
        let localSlots = Set(localEntries.map(\.slot))

        let serverStates: [StateSchema]
        do {
            serverStates = try await listStatesUseCase.execute(romId: romId)
        } catch {
            guard !localSlots.isEmpty else { return [] }
            return [failed("ROM \(romId): could not list server states", error)]
        }

        let serverBySlot = assignSlots(serverStates, scope: scope)
        let slots = localSlots.union(serverBySlot.keys)

        var outcomes: [SlotOutcome] = []
        for slot in slots {
            outcomes.append(await syncSlot(
                romId: romId, slot: slot, server: serverBySlot[slot],
                ownRow: Self.ownRow(in: serverStates, slot: slot, scope: scope), mode: mode, scope: scope
            ))
        }
        return outcomes
    }

    /// Syncs a single slot right after a local save. The state (and, when
    /// captured, its thumbnail) is already written to disk by the caller
    /// before this runs, so this re-reads from disk rather than taking the
    /// bytes as a parameter, keeping this on the same path `syncStates` uses.
    func syncSlot(romId: Int, slot: Int, scope: StateCoreScope) async -> SlotOutcome {
        let states: [StateSchema]
        do {
            states = try await listStatesUseCase.execute(romId: romId)
        } catch {
            // Treating this as "server has nothing" would upload a second row.
            return failed(romId, slot, "could not list server states", error)
        }
        let server = assignSlots(states, scope: scope)[slot]
        return await syncSlot(
            romId: romId, slot: slot, server: server,
            ownRow: Self.ownRow(in: states, slot: slot, scope: scope), mode: .pushOnly, scope: scope
        )
    }

    private func assignSlots(_ states: [StateSchema], scope: StateCoreScope?) -> [Int: StateSchema] {
        let loadable = Self.loadableStates(states, scope: scope)
        let (slotByStateId, overflow) = StateSlots.assign(loadable.map {
            StateSlots.Candidate(id: $0.id, fileName: $0.fileName, updatedAt: $0.updatedAt)
        })
        if overflow > 0 {
            logger.warning("\(overflow) server state(s) skipped: no free slot (max 21)")
        }
        return Self.newestBySlot(loadable, slotByStateId: slotByStateId)
    }

    /// The row this device writes a slot to, whether or not it is the newest:
    /// for a shared core the other device's row can be newer.
    static func ownRow(in states: [StateSchema], slot: Int, scope: StateCoreScope?) -> StateSchema? {
        let name = fileName(slot: slot, scope: scope)
        return states
            .filter { StateSlots.stripServerTag($0.fileName) == name }
            .max { ($0.updatedAt, $0.id) < ($1.updatedAt, $1.id) }
    }

    /// The server states this device's core can load (see `StateCoreScope`).
    static func loadableStates(_ states: [StateSchema], scope: StateCoreScope?) -> [StateSchema] {
        guard let scope else { return states }
        return states.filter { scope.accepts(stateTaggedWith: $0.emulator) }
    }

    /// One row per slot. Two rows can name the same slot when the iPhone and
    /// the Apple TV both save a shared core's slot under their own file name,
    /// the newer one wins.
    static func newestBySlot(_ states: [StateSchema], slotByStateId: [Int: Int]) -> [Int: StateSchema] {
        var bySlot: [Int: StateSchema] = [:]
        for state in states {
            guard let slot = slotByStateId[state.id] else { continue }
            if let current = bySlot[slot], (current.updatedAt, current.id) > (state.updatedAt, state.id) { continue }
            bySlot[slot] = state
        }
        return bySlot
    }

    /// What a slot's decision needs: built once and shared by the acting path
    /// (`syncSlot`) and the read-only peek (`peekSlot`), so the two can never
    /// read local/baseline/server state differently.
    private struct SlotInputs {
        let local: StateSyncDecision.LocalInfo?
        let baseline: StateSyncBaseline?
        let serverInfo: StateSyncDecision.ServerInfo?
    }

    private func slotInputs(romId: Int, slot: Int, server: StateSchema?) -> SlotInputs {
        let localData = try? saveStore.readState(romId: romId, slot: slot)
        let local: StateSyncDecision.LocalInfo? = localData.flatMap { data in
            saveStore.stateModifiedAt(romId: romId, slot: slot).map {
                StateSyncDecision.LocalInfo(modifiedAt: $0, contentHash: SaveContentHash.of(data))
            }
        }
        let baseline = try? saveStore.readStateBaseline(romId: romId, slot: slot)
        let serverInfo = server.map {
            StateSyncDecision.ServerInfo(id: $0.id, updatedAt: $0.updatedAt, fileName: $0.fileName)
        }
        return SlotInputs(local: local, baseline: baseline ?? nil, serverInfo: serverInfo)
    }

    private func syncSlot(
        romId: Int, slot: Int, server: StateSchema?, ownRow: StateSchema?, mode: Mode, scope: StateCoreScope?
    ) async -> SlotOutcome {
        let inputs = slotInputs(romId: romId, slot: slot, server: server)
        backfillProvenanceIfNeeded(romId: romId, slot: slot, server: server, inputs: inputs)

        switch StateSyncDecision.decideFirstStep(local: inputs.local, server: inputs.serverInfo, baseline: inputs.baseline) {
        case .nothing:
            return .inSync
        case .upload:
            guard mode != .pullOnly else { return .skipped }
            return await uploadOverServerRow(romId: romId, slot: slot, server: server, ownRow: ownRow, scope: scope)
        case .download:
            guard mode != .pushOnly, let server else { return .skipped }
            return await download(romId: romId, slot: slot, server: server)
        case .needsServerContent:
            guard let server, let local = inputs.local else { return .skipped }
            return await resolveWithServerContent(
                romId: romId, slot: slot, local: local, server: server,
                baseline: inputs.baseline, ownRow: ownRow, mode: mode, scope: scope
            )
        }
    }

    /// Read-only summary of where this ROM's states stand against the server:
    /// same first-step decision logic as `syncSlot`, but never uploads,
    /// downloads, writes a baseline, or fetches a state's content to compare
    /// it (states can run several MB each, and a sheet opening is not worth
    /// that cost for up to 20 slots). A listing failure always reads as
    /// unavailable, even with no local state, since "in sync" would be a
    /// guess this device cannot back up while offline.
    func statusSummary(romId: Int, scope: StateCoreScope?) async -> StateSyncStatus {
        let localEntries = (try? saveStore.listStates(romId: romId)) ?? []
        let localSlots = Set(localEntries.map(\.slot))

        let serverStates: [StateSchema]
        do {
            serverStates = try await listStatesUseCase.execute(romId: romId)
        } catch {
            return .unavailable
        }

        let serverBySlot = assignSlots(serverStates, scope: scope)
        let slots = localSlots.union(serverBySlot.keys)

        var pending = 0
        for slot in slots {
            if peekSlot(romId: romId, slot: slot, server: serverBySlot[slot]) != .nothing {
                pending += 1
            }
        }

        return pending == 0 ? .inSync : .pending(count: pending)
    }

    private enum SlotPeek: Equatable {
        case nothing, upload, download
        /// First step alone cannot tell upload from download here: resolving
        /// that needs the server's content, which a peek never fetches.
        case needsComparison
    }

    private func peekSlot(romId: Int, slot: Int, server: StateSchema?) -> SlotPeek {
        let inputs = slotInputs(romId: romId, slot: slot, server: server)
        switch StateSyncDecision.decideFirstStep(local: inputs.local, server: inputs.serverInfo, baseline: inputs.baseline) {
        case .nothing: return .nothing
        case .upload: return .upload
        case .download: return .download
        case .needsServerContent: return .needsComparison
        }
    }

    private func resolveWithServerContent(
        romId: Int, slot: Int,
        local: StateSyncDecision.LocalInfo,
        server: StateSchema,
        baseline: StateSyncBaseline?,
        ownRow: StateSchema?,
        mode: Mode,
        scope: StateCoreScope?
    ) async -> SlotOutcome {
        let serverData: Data
        do {
            serverData = try await downloadStateUseCase.execute(id: server.id)
        } catch {
            return failed(romId, slot, "could not fetch server state to compare", error)
        }
        let serverHash = SaveContentHash.of(serverData)
        let serverInfo = StateSyncDecision.ServerInfo(id: server.id, updatedAt: server.updatedAt, fileName: server.fileName)
        let secondStep = StateSyncDecision.decideSecondStep(
            local: local, server: serverInfo, baseline: baseline, serverContentHash: serverHash
        )

        switch secondStep {
        case .nothing:
            return .skipped
        case .recordBaselineOnly:
            recordBaseline(romId: romId, slot: slot, server: server, contentHash: serverHash)
            markIfFromOtherEmulator(romId: romId, slot: slot, server: server)
            return .recordedBaseline
        case .upload:
            guard mode != .pullOnly else { return .skipped }
            return await uploadOverServerRow(romId: romId, slot: slot, server: server, ownRow: ownRow, scope: scope)
        case .download:
            guard mode != .pushOnly else { return .skipped }
            return await applyDownload(romId: romId, slot: slot, server: server, data: serverData)
        }
    }

    private func uploadOverServerRow(
        romId: Int, slot: Int, server: StateSchema?, ownRow: StateSchema?, scope: StateCoreScope?
    ) async -> SlotOutcome {
        guard let server else {
            return await upload(romId: romId, slot: slot, existing: ownRow, scope: scope)
        }
        // `StateSlots.assign` parks a state without a slot name under a
        // synthetic slot whose number shifts as other such states come and
        // go, so only a row whose own name says this slot is overwritten.
        guard StateSlots.slot(fromFileName: server.fileName) == slot else { return .skipped }
        // The other device's row for a shared core stays theirs, this one
        // writes its own next to it.
        return await upload(romId: romId, slot: slot, existing: ownRow, scope: scope)
    }

    private static func fileName(slot: Int, scope: StateCoreScope?) -> String {
        scope?.fileName(slot: slot) ?? StateSlots.fileName(slot: slot)
    }

    private func upload(romId: Int, slot: Int, existing: StateSchema?, scope: StateCoreScope?) async -> SlotOutcome {
        guard let data = try? saveStore.readState(romId: romId, slot: slot), !data.isEmpty else {
            return failed(romId, slot, "no local state to upload")
        }
        let thumbnail = try? saveStore.readThumbnail(romId: romId, slot: slot)
        let fileName = Self.fileName(slot: slot, scope: scope)
        let emulator = scope?.emulatorTag
        do {
            let result: StateSchema
            if let existing {
                result = try await updateStateUseCase.execute(
                    id: existing.id, emulator: emulator, fileName: fileName, fileData: data, screenshotData: thumbnail
                )
            } else {
                result = try await uploadStateUseCase.execute(
                    romId: romId, emulator: emulator, fileName: fileName, fileData: data, screenshotData: thumbnail
                )
            }
            recordBaseline(romId: romId, slot: slot, server: result, contentHash: SaveContentHash.of(data))
        } catch APIClientError.conflict where existing != nil {
            // A new row under the same name gets the same 409, and one under
            // another name would sit outside the channel, so this needs the snapshot path (RomM 5.5+).
            logger.warning("ROM \(romId) slot \(slot): state \(existing?.id ?? 0) is held by a sync channel")
            return .heldBySyncChannel
        } catch {
            return failed(romId, slot, "state upload failed", error)
        }
        return .uploaded
    }

    private func download(romId: Int, slot: Int, server: StateSchema) async -> SlotOutcome {
        do {
            let data = try await downloadStateUseCase.execute(id: server.id)
            return await applyDownload(romId: romId, slot: slot, server: server, data: data)
        } catch {
            return failed(romId, slot, "state download failed", error)
        }
    }

    private func applyDownload(romId: Int, slot: Int, server: StateSchema, data: Data) async -> SlotOutcome {
        do {
            try? saveStore.backupSlotForUndoSave(romId: romId, slot: slot)
            try saveStore.writeState(romId: romId, slot: slot, data: data)
            try? saveStore.setStateModifiedAt(romId: romId, slot: slot, date: server.updatedAt)
            // No authenticated way to fetch a screenshot's bytes exists today
            // (only Kingfisher's unauthenticated, URL-based image loading), so
            // a stale thumbnail from the overwritten content is dropped
            // rather than left showing the wrong picture.
            try? saveStore.deleteThumbnail(romId: romId, slot: slot)
            recordBaseline(romId: romId, slot: slot, server: server, contentHash: SaveContentHash.of(data))
            markIfFromOtherEmulator(romId: romId, slot: slot, server: server)
        } catch {
            return failed(romId, slot, "could not write downloaded state", error)
        }
        return .downloaded
    }

    private func failed(_ romId: Int, _ slot: Int, _ reason: String) -> SlotOutcome {
        failed("ROM \(romId) slot \(slot): \(reason)")
    }

    private func failed(_ romId: Int, _ slot: Int, _ reason: String, _ error: Error) -> SlotOutcome {
        failed("ROM \(romId) slot \(slot): \(reason)", error)
    }

    private func failed(_ message: String) -> SlotOutcome {
        logger.error("\(message)")
        return .failed(message)
    }

    /// The outcome is shown to the user and may repeat the server's answer, the log may not.
    private func failed(_ message: String, _ error: Error) -> SlotOutcome {
        logger.error("\(message) (\(error.logText))")
        return .failed("\(message) (\(error.localizedDescription))")
    }

    private func recordBaseline(romId: Int, slot: Int, server: StateSchema, contentHash: String) {
        let baseline = StateSyncBaseline(serverId: server.id, serverUpdatedAt: server.updatedAt, contentHash: contentHash)
        try? saveStore.writeStateBaseline(romId: romId, slot: slot, baseline: baseline)
    }

    /// Call right after the slot's bytes were taken from `server`.
    private func markIfFromOtherEmulator(romId: Int, slot: Int, server: StateSchema) {
        guard StateSlots.isFromOtherEmulator(fileName: server.fileName, emulator: server.emulator) else { return }
        try? saveStore.markStateFromOtherEmulator(romId: romId, slot: slot)
    }

    /// Slots pulled before the mark existed carry none. While the local bytes
    /// still match what was taken from this server row, they are that row's.
    private func backfillProvenanceIfNeeded(romId: Int, slot: Int, server: StateSchema?, inputs: SlotInputs) {
        guard let server, let baseline = inputs.baseline, baseline.serverId == server.id,
              inputs.local?.contentHash == baseline.contentHash,
              !saveStore.isStateFromOtherEmulator(romId: romId, slot: slot) else { return }
        markIfFromOtherEmulator(romId: romId, slot: slot, server: server)
    }
}
