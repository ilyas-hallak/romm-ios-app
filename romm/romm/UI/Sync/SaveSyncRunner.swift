//
//  SaveSyncRunner.swift
//  romm
//

import Foundation

/// What one manual sync run did.
struct SaveSyncReport: Equatable {
    var uploaded = 0
    var downloaded = 0
    var skippedConflicts = 0
    /// Operations the plan called for that were not carried out because they
    /// no longer applied: a stale plan (the negotiate result covers every
    /// device, and can also outlive a leave-and-return to this screen), no
    /// matching file to act on, or the content was already byte-identical on
    /// both sides (content beats a stale or clock-skewed timestamp). Not
    /// failures, just nothing to do anymore.
    var skipped = 0
    var failed = 0
    /// Saves of other apps kept on this device until the server answers again.
    var waiting = 0
    var errors: [String] = []
    /// What the run did with each external app's matched saves. Kept apart
    /// from the totals because nothing is ever written back into those
    /// folders, so their rows have no other way to say what happened.
    var externalApps: [ExternalEmulatorID: ExternalAppOutcome] = [:]

    /// One external app's share of a run.
    struct ExternalAppOutcome: Equatable {
        var uploaded = 0
        var failed = 0
        /// Saves the server refused, so they are still only in the app's
        /// folder. Counted apart from failures: nothing went wrong here, the
        /// save just did not make it up.
        var conflicts = 0
        /// Saves kept on this device until the server answers again.
        var waiting = 0
        /// Saves that may belong to another account.
        var notOwn = 0
    }

    /// One line describing what this run did. Shared between the overview and
    /// the per-game sheet so the two never phrase the same report differently.
    var summaryText: String {
        if uploaded == 0, downloaded == 0, skippedConflicts == 0, skipped == 0, failed == 0, waiting == 0 {
            return String(localized: "Nothing to sync, everything is up to date.")
        }
        var parts = [
            String(localized: "\(uploaded) uploaded"),
            String(localized: "\(downloaded) downloaded")
        ]
        if skippedConflicts > 0 {
            parts.append(Self.conflictsLeft(skippedConflicts))
        }
        if skipped > 0 {
            parts.append(String(localized: "\(skipped) skipped"))
        }
        if waiting > 0 {
            parts.append(String(localized: "\(waiting) waiting"))
        }
        var summary = parts.joined(separator: ", ")
        if failed > 0 {
            summary += " " + String(localized: "(\(failed) failed)")
        }
        return summary
    }

    /// Failure messages, capped so one bad run cannot flood the screen.
    var cappedErrors: [String] {
        guard !errors.isEmpty else { return [] }
        let shown = Array(errors.prefix(3))
        let remaining = errors.count - shown.count
        guard remaining > 0 else { return shown }
        return shown + [String(localized: "and \(remaining) more")]
    }

    static func waitingText(_ count: Int) -> String {
        count == 1
            ? String(localized: "1 save from another app is waiting for the server.")
            : String(localized: "\(count) saves from other apps are waiting for the server.")
    }

    static func conflictsLeft(_ count: Int) -> String {
        count == 1
            ? String(localized: "1 conflict left")
            : String(localized: "\(count) conflicts left")
    }
}

@MainActor
protocol PSaveSyncRunner {
    /// Runs `preview` (battery uploads/downloads for this device, conflicts
    /// left untouched) and, separately, uploads whatever the external apps'
    /// scans matched. One failure never stops the rest of the run.
    /// `stateRomIds` scopes the save-states pass: `nil` checks every ROM this
    /// device holds anything for, a concrete list limits it to those ROMs.
    func run(
        preview: SyncPreview,
        externalScans: [ExternalEmulatorID: ExternalSaveScan],
        stateRomIds: [Int]?
    ) async -> SaveSyncReport
    /// For when the server gave no plan: keeps the external apps' saves, which
    /// may be written over before it is back.
    /// - Returns: `nil` when there was nothing to keep.
    func holdExternalSaves(_ scans: [ExternalEmulatorID: ExternalSaveScan]) -> SaveSyncReport?
}

/// Executes an already-negotiated `SyncPreview`, plus the external emulator
/// apps' matched saves the preview never covered.
///
/// Lives beside the automatic sync service rather than as a UseCase: it
/// composes several of the Save/State UseCases, and a UseCase may not call
/// another one. Composition belongs here, in a Session-layer service the
/// ViewModel drives.
@MainActor
final class SaveSyncRunner: PSaveSyncRunner {

    private let logger = Logger.sync

    private let saveStore: PSaveStore
    private let uploadSaveUseCase: PUploadSaveUseCase
    private let completeSyncSessionUseCase: PCompleteSyncSessionUseCase
    private let externalSaveUploader: PExternalSaveUploader
    private let recordRunUseCase: PRecordSaveSyncRunUseCase
    /// Resolves a ROM's platform slug to gate the GBA RTC footer trim;
    /// local-only, no network, so cheap to call per download.
    private let getDownloadedROMUseCase: PGetDownloadedROMUseCase
    private let serverData: PServerDataScope
    /// Routes every state slot through the same decision logic
    /// `CloudSaveSyncService` uses, so the two never grow different ideas of
    /// "changed".
    private let stateSyncCoordinator: PStateSyncCoordinator
    /// Runs the download/trim/write/confirm chain this runner shares with
    /// `CloudSaveSyncService` and `BatteryConflictResolver` (see issue #212).
    private let batteryDownloadChain: BatteryDownloadChain

    init(
        saveStore: PSaveStore,
        uploadSaveUseCase: PUploadSaveUseCase,
        downloadSaveUseCase: PDownloadSaveUseCase,
        confirmSaveDownloadUseCase: PConfirmSaveDownloadUseCase,
        listServerStatesUseCase: PListServerStatesUseCase,
        uploadStateUseCase: PUploadStateUseCase,
        updateStateUseCase: PUpdateStateUseCase,
        downloadStateUseCase: PDownloadStateUseCase,
        stateSyncCoordinator: PStateSyncCoordinator? = nil,
        completeSyncSessionUseCase: PCompleteSyncSessionUseCase,
        externalSaveUploader: PExternalSaveUploader,
        recordRunUseCase: PRecordSaveSyncRunUseCase,
        getDownloadedROMUseCase: PGetDownloadedROMUseCase,
        serverData: PServerDataScope = SingleServerDataScope()
    ) {
        self.saveStore = saveStore
        self.uploadSaveUseCase = uploadSaveUseCase
        self.completeSyncSessionUseCase = completeSyncSessionUseCase
        self.externalSaveUploader = externalSaveUploader
        self.recordRunUseCase = recordRunUseCase
        self.getDownloadedROMUseCase = getDownloadedROMUseCase
        self.serverData = serverData
        self.stateSyncCoordinator = stateSyncCoordinator ?? StateSyncCoordinator(
            saveStore: saveStore,
            listStatesUseCase: listServerStatesUseCase,
            uploadStateUseCase: uploadStateUseCase,
            updateStateUseCase: updateStateUseCase,
            downloadStateUseCase: downloadStateUseCase
        )
        self.batteryDownloadChain = BatteryDownloadChain(
            saveStore: saveStore,
            downloadSaveUseCase: downloadSaveUseCase,
            confirmSaveDownloadUseCase: confirmSaveDownloadUseCase
        )
    }

    func run(
        preview: SyncPreview,
        externalScans: [ExternalEmulatorID: ExternalSaveScan],
        stateRomIds: [Int]?
    ) async -> SaveSyncReport {
        var report = SaveSyncReport()
        report.skippedConflicts = preview.conflicts.count

        // Only the battery upload/download outcomes below actually came from
        // the negotiated plan, so only they are reported back to the session
        // negotiate opened. States (never part of the plan, see
        // SyncPreviewUseCase) and external-app uploads (never negotiated at
        // all) still show up in `report` for the UI, just not in this tally.
        var negotiatedCompleted = 0
        var negotiatedFailed = 0

        for op in preview.uploads where serverData.canSync(romId: op.romId) {
            let outcome = await runBatteryUpload(op, deviceId: preview.deviceId, sessionId: preview.sessionId)
            apply(outcome, to: &report)
            tally(outcome, completed: &negotiatedCompleted, failed: &negotiatedFailed)
        }
        // A preview can carry more than one download candidate per ROM (an
        // autosave row and a battery row both planned, say); only the newest
        // is ever applied, matching the picking `SyncPreviewUseCase` already
        // does. Redone here too so this runner stays correct independent of
        // whatever preview it is handed (see issue #208).
        let downloadsByRomId = Dictionary(
            grouping: preview.downloads.filter { serverData.canSync(romId: $0.romId) }, by: \.romId
        )
        let downloads = downloadsByRomId.values.compactMap {
            BatteryDownloadPicker.pickNewest($0, updatedAt: \.serverUpdatedAt)
        }
        for op in downloads {
            let outcome = await runBatteryDownload(op, deviceId: preview.deviceId)
            apply(outcome, to: &report)
            tally(outcome, completed: &negotiatedCompleted, failed: &negotiatedFailed)
        }

        // States are not part of the negotiate plan (see SyncPreviewUseCase),
        // so every ROM this device holds anything for is checked slot by slot.
        let romIds = stateRomIds ?? (try? saveStore.listRomIds()) ?? []
        for romId in romIds where serverData.canSync(romId: romId) {
            for outcome in await runStatesSync(romId: romId) {
                apply(outcome, to: &report)
            }
        }

        apply(await externalSaveUploader.upload(scans: externalScans, deviceId: preview.deviceId), to: &report)

        logger.info("Manual sync finished: uploaded=\(report.uploaded) "
            + "downloaded=\(report.downloaded) conflicts=\(report.skippedConflicts) "
            + "skipped=\(report.skipped) failed=\(report.failed)")

        // What the account badge reads. Recorded here because this is the one
        // place a whole run ends with a real result, so the badge never has to
        // negotiate with the server just to have something to show.
        record(report)

        // Purely the server's own bookkeeping (see CompleteSyncSessionUseCase),
        // and only meaningful when negotiate actually opened a session.
        if let sessionId = preview.sessionId {
            do {
                try await completeSyncSessionUseCase.execute(
                    sessionId: sessionId,
                    operationsCompleted: negotiatedCompleted,
                    operationsFailed: negotiatedFailed
                )
            } catch {
                logger.warning("Could not close sync session \(sessionId): \(error.localizedDescription)")
            }
        }

        return report
    }

    func holdExternalSaves(_ scans: [ExternalEmulatorID: ExternalSaveScan]) -> SaveSyncReport? {
        var report = SaveSyncReport()
        apply(externalSaveUploader.hold(scans: scans), to: &report)
        guard report.waiting + report.failed > 0 else { return nil }
        record(report)
        return report
    }

    private func apply(_ results: [ExternalEmulatorID: [ExternalSaveOutcome]], to report: inout SaveSyncReport) {
        for (emulator, outcomes) in results {
            var perApp = SaveSyncReport.ExternalAppOutcome()
            for outcome in outcomes {
                apply(outcome, to: &report)
                apply(outcome, to: &perApp)
            }
            report.externalApps[emulator] = perApp
        }
    }

    private func record(_ report: SaveSyncReport) {
        recordRunUseCase.execute(SaveSyncOutcome(
            date: Date(),
            uploaded: report.uploaded,
            downloaded: report.downloaded,
            conflicts: report.skippedConflicts,
            failed: report.failed + report.waiting,
            failureReason: report.failed == 0 && report.waiting > 0 ? SaveSyncReport.waitingText(report.waiting) : nil
        ))
    }

    // MARK: - Battery (this device)

    /// Uploads under the battery slot. `preview` lists every device's planned
    /// operations, not just this one's (see `SyncPreview`), so an upload op
    /// is only followed through when this device actually holds a local
    /// battery file whose timestamp is not older than the server state the
    /// operation was computed against; otherwise it would push another
    /// device's stale plan as if it were this device's own newer save.
    ///
    /// Dedup against an existing identical save is the server's job now (a
    /// slotted upload whose content hash matches is discarded server-side and
    /// the existing row handed back, see the sync API spec), so this never
    /// checks content hashes before uploading.
    private func runBatteryUpload(_ op: SyncPreviewOperation, deviceId: String, sessionId: String?) async -> StepOutcome {
        guard let data = try? saveStore.readBattery(romId: op.romId), !data.isEmpty,
              !BatterySaveBlank.isBlank(data) else {
            return .skipped
        }
        if let serverUpdatedAt = op.serverUpdatedAt {
            guard let localMTime = saveStore.batteryModifiedAt(romId: op.romId), localMTime >= serverUpdatedAt else {
                return .skipped
            }
        }

        do {
            // The server stamps its own timestamp onto every slot upload's
            // file name, so the name is pure decoration and never lets a
            // slot upload match an existing row by name. Reusing
            // `op.serverFileName` (itself already stamped) would only grow a
            // second timestamp onto it on every run, so this always uploads
            // under the same fallback name (see `BatterySaveFileName`).
            _ = try await uploadSaveUseCase.execute(
                romId: op.romId,
                emulator: nil,
                slot: SaveSlot.battery,
                deviceId: deviceId,
                sessionId: sessionId,
                autocleanup: true,
                // The server planned this upload itself, so it has already
                // decided this device's save wins. Without `overwrite` it would
                // then refuse its own plan with 409 whenever the slot holds a
                // row this device never synced, and since negotiate keeps
                // planning the same upload, the save could never go up at all.
                overwrite: true,
                fileName: BatterySaveFileName.fallback(romId: op.romId),
                fileData: data,
                screenshotData: nil
            )
        } catch APIClientError.conflict {
            // `overwrite` above switches the server's guard off entirely, so
            // this should not happen anymore. Kept so a server that refuses
            // anyway is never reported as a failed upload: the next negotiate
            // plans around whatever state it is in.
            return .conflict
        } catch {
            return .failed("ROM \(op.romId): battery upload failed (\(error.localizedDescription))")
        }
        return .uploaded
    }

    /// Downloads are resolved by the save id the plan already carries
    /// (`op.saveId`), not by matching a file name against a freshly listed
    /// server save: two saves of the same ROM can share a name, and the id
    /// is the only thing that unambiguously names one row.
    private func runBatteryDownload(_ op: SyncPreviewOperation, deviceId: String) async -> StepOutcome {
        guard let saveId = op.saveId else {
            return .skipped
        }

        // A null slot is archival (pre-slot servers, or rows negotiate already
        // excludes from pairing), never a candidate. Any other slot (battery,
        // autosave, a web upload's default, ...) is fair game: see issue #208.
        guard op.slot != nil else {
            return .skipped
        }

        // Content beats timestamp: a clock-skewed write can make the server
        // copy look newer while it is actually byte-identical to what is
        // already on disk here. Downloading it would just churn the same
        // bytes back and forth. Uses the hash the plan already carries, so
        // this never has to refetch the save just to compare it.
        if let serverContentHash = op.serverContentHash,
           let localData = try? saveStore.readBattery(romId: op.romId),
           SaveContentHash.of(localData) == serverContentHash {
            return .skipped
        }

        // The screen keeps its loaded plan across a leave-and-return, so it
        // can be stale by the time this runs, e.g. an automatic push already
        // wrote a newer local battery in the meantime. A blank or missing
        // local battery never blocks the download regardless of timestamps.
        let localMTime = saveStore.batteryModifiedAt(romId: op.romId)
        let localIsBlank = BatteryLocalBattery.isBlankOrMissing(in: saveStore, romId: op.romId)
        guard BatteryDownloadDecision.shouldApply(
            candidateUpdatedAt: op.serverUpdatedAt, localModifiedAt: localMTime, localIsBlank: localIsBlank
        ) else {
            return .skipped
        }

        do {
            let platformSlug = try? getDownloadedROMUseCase.execute(romId: op.romId).rom.platformSlug
            let result = try await batteryDownloadChain.apply(
                romId: op.romId, saveId: saveId, deviceId: deviceId,
                serverUpdatedAt: op.serverUpdatedAt, platformSlug: platformSlug
            ) { trimmed in
                // A blank candidate must never overwrite a real local save,
                // but the server still has to be told this id was seen, or
                // it keeps replanning the same download forever.
                BatteryDownloadDecision.mayReplaceLocal(downloaded: trimmed, localIsBlank: localIsBlank)
            }
            return result.wrote ? .downloaded : .skipped
        } catch {
            return .failed("ROM \(op.romId): battery download failed (\(error.localizedDescription))")
        }
    }

    // MARK: - Save states (this device)

    /// Negotiate's id namespace mixes saves and states, so states are synced
    /// on their own, through the same `StateSyncCoordinator` the automatic
    /// pre-launch pull uses.
    private func runStatesSync(romId: Int) async -> [StepOutcome] {
        await stateSyncCoordinator.syncStates(romId: romId, mode: .bidirectional, emulator: nil).map {
            mapSlotOutcome($0, romId: romId)
        }
    }

    private func mapSlotOutcome(_ outcome: StateSyncCoordinator.SlotOutcome, romId: Int) -> StepOutcome {
        switch outcome {
        case .uploaded: return .uploaded
        case .downloaded: return .downloaded
        case .skipped, .recordedBaseline: return .skipped
        case .heldBySyncChannel: return .failed("ROM \(romId): \(StateSyncCoordinator.heldBySyncChannelReason)")
        case .keptAsBranch: return .failed("ROM \(romId): \(StateSyncCoordinator.keptAsBranchReason)")
        case .failed(let message): return .failed(message)
        }
    }

    // MARK: - External emulator apps (upload only)

    // MARK: - Report bookkeeping

    private enum StepOutcome {
        case uploaded
        case downloaded
        case skipped
        /// The server rejected an upload with HTTP 409 (slot moved since this
        /// device's last sync). Counted alongside the conflicts negotiate
        /// already flagged up front, not as a failure.
        case conflict
        case failed(String)
    }

    /// Separate from `apply`: this only feeds the session-completion call,
    /// which must reflect the negotiated plan alone, not the report's full
    /// totals (see the `run` doc comment above).
    private func tally(_ outcome: StepOutcome, completed: inout Int, failed: inout Int) {
        switch outcome {
        case .uploaded, .downloaded:
            completed += 1
        case .failed:
            failed += 1
        case .skipped, .conflict:
            break
        }
    }

    /// The same outcome again, for the one app it belongs to. Its row says
    /// what happened to that app's saves, which the run totals cannot.
    private func apply(_ outcome: ExternalSaveOutcome, to app: inout SaveSyncReport.ExternalAppOutcome) {
        switch outcome {
        case .uploaded: app.uploaded += 1
        case .failed: app.failed += 1
        case .conflict: app.conflicts += 1
        case .waiting: app.waiting += 1
        case .notOwn: app.notOwn += 1
        case .notNewer: break
        }
    }

    private func apply(_ outcome: ExternalSaveOutcome, to report: inout SaveSyncReport) {
        switch outcome {
        case .uploaded: apply(StepOutcome.uploaded, to: &report)
        case .conflict: apply(StepOutcome.conflict, to: &report)
        case .failed(let message): apply(StepOutcome.failed(message), to: &report)
        case .waiting: report.waiting += 1
        case .notNewer, .notOwn: break
        }
    }

    private func apply(_ outcome: StepOutcome, to report: inout SaveSyncReport) {
        switch outcome {
        case .uploaded:
            report.uploaded += 1
        case .downloaded:
            report.downloaded += 1
        case .skipped:
            report.skipped += 1
        case .conflict:
            report.skippedConflicts += 1
        case .failed(let message):
            report.failed += 1
            report.errors.append(message)
            logger.error("\(message)")
        }
    }
}
