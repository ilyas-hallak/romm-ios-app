//
//  TVGameDataLoader.swift
//  romm
//
//  Loads the save states and saves shown on the Apple TV detail screen,
//  mixing the server list with this device's local slots. Not a UseCase: it
//  composes several (list, sync, save store), the same reasoning as
//  `CloudSaveSyncService`.
//

import Foundation

@MainActor
final class TVGameDataLoader {
    private let listStatesUseCase: PListServerStatesUseCase
    private let listSavesUseCase: PListServerSavesUseCase
    private let stateSyncCoordinator: PStateSyncCoordinator
    private let saveStore: PSaveStore
    private let coverURLResolver: CoverURLResolver

    init(
        listStatesUseCase: PListServerStatesUseCase,
        listSavesUseCase: PListServerSavesUseCase,
        stateSyncCoordinator: PStateSyncCoordinator,
        saveStore: PSaveStore,
        coverURLResolver: CoverURLResolver
    ) {
        self.listStatesUseCase = listStatesUseCase
        self.listSavesUseCase = listSavesUseCase
        self.stateSyncCoordinator = stateSyncCoordinator
        self.saveStore = saveStore
        self.coverURLResolver = coverURLResolver
    }

    /// Lists every server state for this ROM, newest first, without
    /// downloading any of them: `isLocal` tells the screen which already
    /// have a local slot, `resolveSlotForLaunch` fetches one on demand once
    /// the player actually picks it. A state no core on this device can load
    /// is still listed, with `slot == nil`, so the screen can grey it out
    /// instead of hiding it.
    ///
    /// Offline or on any other listing failure this falls back to this
    /// device's local slots alone, each marked `isLocal`, rather than
    /// showing nothing.
    func loadStates(romId: Int, scope: StateCoreScope?) async throws -> [TVStateEntry] {
        let states = try await listStatesUseCase.execute(romId: romId)
        return Self.buildStateEntries(
            states: states, scope: scope, saveStore: saveStore, romId: romId, coverURLResolver: coverURLResolver
        )
        .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Local-only fallback for `loadStates`, used once that call's server
    /// listing has failed.
    func localStatesOnly(romId: Int) -> [TVStateEntry] {
        let local = (try? saveStore.listStates(romId: romId)) ?? []
        return local
            .map { entry in
                TVStateEntry(
                    id: entry.slot, slot: entry.slot, updatedAt: entry.modifiedAt,
                    screenshotURLString: nil,
                    localThumbnailData: (try? saveStore.readThumbnail(romId: romId, slot: entry.slot)) ?? nil,
                    isLocal: true
                )
            }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    static func buildStateEntries(
        states: [StateSchema], scope: StateCoreScope?, saveStore: PSaveStore, romId: Int,
        coverURLResolver: CoverURLResolver
    ) -> [TVStateEntry] {
        // Without a core nothing plays here, and the states belong to a streamed game.
        let loadable = scope == nil ? [] : StateSyncCoordinator.loadableStates(states, scope: scope)
        let (slotByStateId, _) = StateSlots.assign(loadable.map {
            StateSlots.Candidate(id: $0.id, fileName: $0.fileName, updatedAt: $0.updatedAt)
        })
        let localSlots = Set(((try? saveStore.listStates(romId: romId)) ?? []).map(\.slot))

        return states.map { state in
            let slot = slotByStateId[state.id]
            return TVStateEntry(
                id: state.id,
                slot: slot,
                updatedAt: state.updatedAt,
                screenshotURLString: coverURLResolver.absoluteURLString(for: state.screenshot?.downloadPath),
                isLocal: slot.map(localSlots.contains) ?? false
            )
        }
    }

    /// Every save the server holds for this ROM, newest first. `isLocal`
    /// marks the one row whose content is exactly the local battery file.
    func loadSaves(romId: Int) async throws -> [TVSaveEntry] {
        let saves = try await listSavesUseCase.execute(romId: romId)
        let localHash = ((try? saveStore.readBattery(romId: romId)) ?? nil).map(SaveContentHash.of)
        return saves
            .map { save in
                TVSaveEntry(
                    id: save.id,
                    updatedAt: save.updatedAt,
                    screenshotURLString: coverURLResolver.absoluteURLString(for: save.screenshot?.downloadPath),
                    isLocal: localHash != nil && save.contentHash == localHash
                )
            }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    /// Resolves `entry` to the local slot it can be resumed from, pulling it
    /// down from the server first when it isn't local yet (the same
    /// pre-launch pull every session already runs, just ahead of time).
    /// `nil` when this device cannot load the entry at all, or the pull
    /// failed to bring the slot down, so the caller never starts a "resume"
    /// that silently plays a fresh game instead.
    func resolveSlotForLaunch(romId: Int, entry: TVStateEntry, scope: StateCoreScope) async -> Int? {
        guard let slot = entry.slot else { return nil }
        guard !entry.isLocal else { return slot }
        _ = await stateSyncCoordinator.syncStates(romId: romId, mode: .pullOnly, scope: scope)
        let isNowLocal = ((try? saveStore.listStates(romId: romId)) ?? []).contains { $0.slot == slot }
        return isNowLocal ? slot : nil
    }
}
