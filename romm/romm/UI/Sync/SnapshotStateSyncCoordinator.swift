import Foundation

/// Syncs one ROM's save states through a RomM 5.5 save channel: states are
/// read from the channel's current snapshot and written as a new snapshot on
/// top of it, since 5.5 refuses legacy state writes once a channel holds them.
///
/// States share the channel the server files our battery saves under, so a
/// snapshot keeps the save and the states a player made together. The battery
/// itself is left out of every manifest and carries over from the parent.
final class SnapshotStateSyncCoordinator: PStateSyncCoordinator {
    typealias SlotOutcome = StateSyncCoordinator.SlotOutcome

    private struct Context {
        let target: StateChannelTarget
        let bank: SnapshotStateBank
        let deviceId: String?
    }

    private struct Upload {
        let slot: Int
        let core: String
        let data: Data
        let contentHash: String
        let thumbnail: Data?
    }

    private let logger = Logger.sync
    private let saveStore: PSaveStore
    private let syncDevice: PSyncDeviceRepository
    private let findChannelUseCase: PFindStateChannelUseCase
    private let pushSnapshotUseCase: PPushSnapshotUseCase
    private let downloadStateUseCase: PDownloadStateUseCase

    init(
        saveStore: PSaveStore,
        syncDevice: PSyncDeviceRepository,
        findChannelUseCase: PFindStateChannelUseCase,
        pushSnapshotUseCase: PPushSnapshotUseCase,
        downloadStateUseCase: PDownloadStateUseCase
    ) {
        self.saveStore = saveStore
        self.syncDevice = syncDevice
        self.findChannelUseCase = findChannelUseCase
        self.pushSnapshotUseCase = pushSnapshotUseCase
        self.downloadStateUseCase = downloadStateUseCase
    }

    func syncStates(romId: Int, mode: StateSyncCoordinator.Mode, scope: StateCoreScope?) async -> [SlotOutcome] {
        let localSlots = localSlotSet(romId: romId)
        let context: Context
        do {
            context = try await loadContext(romId: romId, scope: scope)
        } catch {
            guard !localSlots.isEmpty else { return [] }
            return [failed("ROM \(romId): could not read the save channel", error)]
        }
        let slots = localSlots.union(context.bank.entries.keys).sorted()
        return await sync(romId: romId, slots: slots, context: context, mode: mode, scope: scope)
    }

    func syncSlot(romId: Int, slot: Int, scope: StateCoreScope) async -> SlotOutcome {
        let context: Context
        do {
            context = try await loadContext(romId: romId, scope: scope)
        } catch {
            return failed(romId, slot, "could not read the save channel", error)
        }
        let outcomes = await sync(romId: romId, slots: [slot], context: context, mode: .pushOnly, scope: scope)
        return outcomes.first ?? .skipped
    }

    /// Read-only: never transfers or writes anything locally. A slot whose
    /// server hash is unknown counts as pending rather than being fetched.
    func statusSummary(romId: Int, scope: StateCoreScope?) async -> StateSyncCoordinator.StateSyncStatus {
        let context: Context
        do {
            context = try await loadContext(romId: romId, scope: scope)
        } catch {
            return .unavailable
        }
        let slots = localSlotSet(romId: romId).union(context.bank.entries.keys)
        let pending = slots.filter { slot in
            let entry = context.bank.entries[slot]
            if entry != nil && entry?.contentHash == nil { return true }
            let action = SnapshotStateDecision.decide(
                local: localInfo(romId: romId, slot: slot)?.info,
                server: entry.flatMap { serverInfo($0, bank: context.bank) },
                baseline: try? saveStore.readStateBaseline(romId: romId, slot: slot)
            )
            return action == .upload || action == .download
        }.count
        return pending == 0 ? .inSync : .pending(count: pending)
    }

    // MARK: - Sync

    private func loadContext(romId: Int, scope: StateCoreScope?) async throws -> Context {
        let deviceId = await syncDevice.deviceId()
        let target = try await findChannelUseCase.execute(romId: romId, deviceId: deviceId)
        let bank = SnapshotStateBank(snapshot: target.channel?.current, scope: scope)
        return Context(target: target, bank: bank, deviceId: deviceId)
    }

    private func sync(
        romId: Int, slots: [Int], context: Context,
        mode: StateSyncCoordinator.Mode, scope: StateCoreScope?
    ) async -> [SlotOutcome] {
        var outcomes: [Int: SlotOutcome] = [:]
        var uploads: [Upload] = []
        for slot in slots {
            let local = localInfo(romId: romId, slot: slot)
            let entry = context.bank.entries[slot]
            var serverData: Data?
            var server = entry.flatMap { serverInfo($0, bank: context.bank) }
            if let entry, server == nil {
                // No hash from the server: only the bytes can tell.
                do {
                    let data = try await downloadStateUseCase.execute(id: entry.stateId)
                    serverData = data
                    server = SnapshotStateDecision.Server(
                        contentHash: SaveContentHash.of(data),
                        snapshotCreatedAt: context.bank.createdAt ?? .distantPast
                    )
                } catch {
                    outcomes[slot] = failed(romId, slot, "could not fetch server state", error)
                    continue
                }
            }
            let baseline = try? saveStore.readStateBaseline(romId: romId, slot: slot)

            switch SnapshotStateDecision.decide(local: local?.info, server: server, baseline: baseline) {
            case .nothing:
                outcomes[slot] = .inSync
            case .recordBaselineOnly:
                guard let entry, let server else { continue }
                recordBaseline(romId: romId, slot: slot, stateId: entry.stateId, bank: context.bank, contentHash: server.contentHash)
                markIfFromOtherEmulator(romId: romId, slot: slot, entry: entry)
                outcomes[slot] = .recordedBaseline
            case .download:
                guard mode != .pushOnly, let entry else {
                    outcomes[slot] = .skipped
                    continue
                }
                outcomes[slot] = await download(romId: romId, slot: slot, entry: entry, bank: context.bank, prefetched: serverData)
            case .upload:
                guard mode != .pullOnly, let local else {
                    outcomes[slot] = .skipped
                    continue
                }
                guard let core = context.bank.core(forUploadOf: slot, scope: scope) else {
                    // Nothing says which emulator wrote it; the next session that saves this slot pushes it.
                    logger.info("ROM \(romId) slot \(slot): no core known yet, state stays local")
                    outcomes[slot] = .skipped
                    continue
                }
                uploads.append(Upload(
                    slot: slot, core: core, data: local.data, contentHash: local.info.contentHash,
                    thumbnail: try? saveStore.readThumbnail(romId: romId, slot: slot)
                ))
            }
        }

        if !uploads.isEmpty {
            outcomes.merge(await push(romId: romId, uploads: uploads, context: context, scope: scope)) { _, pushed in pushed }
        }
        return slots.compactMap { outcomes[$0] }
    }

    /// One snapshot for all slots of a run, so a manual sync does not use up
    /// the channel's history with one snapshot per slot.
    private func push(romId: Int, uploads: [Upload], context: Context, scope: StateCoreScope?) async -> [Int: SlotOutcome] {
        func all(_ outcome: SlotOutcome) -> [Int: SlotOutcome] {
            Dictionary(uniqueKeysWithValues: uploads.map { ($0.slot, outcome) })
        }

        var newSlots: [String: [String: String]] = [:]
        for upload in uploads {
            newSlots[upload.core, default: [:]][SnapshotStateBank.slotKey(upload.slot)] = upload.contentHash
        }
        guard let states = context.bank.manifestStates(uploading: newSlots) else {
            return all(failed("ROM \(romId): the server lists a state without a hash, pushing would drop it"))
        }

        let channel = context.target.channel
        // Explicit, never inferred: the push lands on exactly the snapshot this
        // run compared against, or becomes a branch instead of overwriting.
        let manifest = SnapshotManifest(
            romFileId: context.target.romFileId,
            channelId: channel?.id,
            label: channel == nil ? SaveChannelPicker.stateChannelLabel : nil,
            expectedCurrentId: context.bank.snapshotId,
            parentSnapshotId: context.bank.snapshotId,
            emulator: scope?.emulatorTag,
            states: states
        )
        let parts = uploads.map {
            SnapshotStatePart(core: $0.core, slot: SnapshotStateBank.slotKey($0.slot), data: $0.data, screenshot: $0.thumbnail)
        }

        do {
            switch try await pushSnapshotUseCase.execute(manifest: manifest, parts: parts, deviceId: context.deviceId) {
            case .stored(let snapshot):
                let bank = SnapshotStateBank(snapshot: snapshot, scope: nil)
                for upload in uploads {
                    let stateId = snapshot.states[upload.core]?[SnapshotStateBank.slotKey(upload.slot)]?.id ?? 0
                    recordBaseline(romId: romId, slot: upload.slot, stateId: stateId, bank: bank, contentHash: upload.contentHash)
                }
                return all(.uploaded)
            case .branched:
                logger.warning("ROM \(romId): channel moved during the push, kept as a branch")
                return all(.keptAsBranch)
            }
        } catch {
            return all(failed("ROM \(romId): snapshot push failed", error))
        }
    }

    private func download(
        romId: Int, slot: Int, entry: SnapshotStateBank.Entry,
        bank: SnapshotStateBank, prefetched: Data?
    ) async -> SlotOutcome {
        do {
            let data: Data
            if let prefetched {
                data = prefetched
            } else {
                data = try await downloadStateUseCase.execute(id: entry.stateId)
            }
            try? saveStore.backupSlotForUndoSave(romId: romId, slot: slot)
            try saveStore.writeState(romId: romId, slot: slot, data: data)
            if let createdAt = bank.createdAt {
                try? saveStore.setStateModifiedAt(romId: romId, slot: slot, date: createdAt)
            }
            // The downloaded state's screenshot needs an authenticated fetch we
            // do not have, so the stale local one goes rather than misleads.
            try? saveStore.deleteThumbnail(romId: romId, slot: slot)
            recordBaseline(romId: romId, slot: slot, stateId: entry.stateId, bank: bank, contentHash: SaveContentHash.of(data))
            markIfFromOtherEmulator(romId: romId, slot: slot, entry: entry)
            return .downloaded
        } catch {
            return failed(romId, slot, "state download failed", error)
        }
    }

    // MARK: - Helpers

    private func localSlotSet(romId: Int) -> Set<Int> {
        Set(((try? saveStore.listStates(romId: romId)) ?? []).map(\.slot))
    }

    private func localInfo(romId: Int, slot: Int) -> (info: SnapshotStateDecision.Local, data: Data)? {
        guard let data = try? saveStore.readState(romId: romId, slot: slot), !data.isEmpty,
              let modifiedAt = saveStore.stateModifiedAt(romId: romId, slot: slot) else { return nil }
        return (SnapshotStateDecision.Local(modifiedAt: modifiedAt, contentHash: SaveContentHash.of(data)), data)
    }

    private func serverInfo(_ entry: SnapshotStateBank.Entry, bank: SnapshotStateBank) -> SnapshotStateDecision.Server? {
        entry.contentHash.map {
            SnapshotStateDecision.Server(contentHash: $0.lowercased(), snapshotCreatedAt: bank.createdAt ?? .distantPast)
        }
    }

    /// A bank without a session's emulator also holds libretro cores, whose
    /// states the native engine can't read.
    private func markIfFromOtherEmulator(romId: Int, slot: Int, entry: SnapshotStateBank.Entry) {
        guard entry.core != StateSlots.nativeEmulatorTag else { return }
        try? saveStore.markStateFromOtherEmulator(romId: romId, slot: slot)
    }

    private func recordBaseline(romId: Int, slot: Int, stateId: Int, bank: SnapshotStateBank, contentHash: String) {
        let baseline = StateSyncBaseline(
            serverId: stateId,
            serverUpdatedAt: bank.createdAt ?? .distantPast,
            contentHash: contentHash
        )
        try? saveStore.writeStateBaseline(romId: romId, slot: slot, baseline: baseline)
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
}
