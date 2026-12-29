import Foundation

enum ExternalSaveOutcome: Equatable {
    case uploaded
    /// The server already has this state or a newer one.
    case notNewer
    /// The server's save changed while this one was on its way.
    case conflict
    /// The server gave no usable answer, so a copy is kept for later.
    case waiting
    /// It may be another account's, so it stays where it is.
    case notOwn
    case failed(String)
}

@MainActor
protocol PExternalSaveUploader {
    /// Sends what the scans found, and what has been waiting since earlier.
    /// Every app that was looked at gets an entry, even when it had nothing.
    func upload(
        scans: [ExternalEmulatorID: ExternalSaveScan], deviceId: String
    ) async -> [ExternalEmulatorID: [ExternalSaveOutcome]]
    /// Keeps copies of what the scans found, for when there is not even a plan.
    func hold(scans: [ExternalEmulatorID: ExternalSaveScan]) -> [ExternalEmulatorID: [ExternalSaveOutcome]]
    /// Sends only what is waiting, for when the server may be back.
    func retryWaiting() async
}

/// Every sync has its own uploader, but two must not send the same copy.
@MainActor
final class ExternalSaveActivity {
    static let shared = ExternalSaveActivity()
    var isRunning = false
}

/// Uploads saves written by other emulator apps.
///
/// They are never part of the negotiated plan, so this has to make sure itself
/// that nothing newer on the server is replaced: without knowing the server's
/// saves, nothing is sent.
@MainActor
final class ExternalSaveUploader: PExternalSaveUploader {
    private struct Candidate {
        let save: ExternalSaveCopy
        /// `nil` for a copy that has been waiting.
        let file: (url: URL, grant: ExternalSaveFolderGrant)?
    }

    private struct ServerSaves {
        /// `distantPast` when the server has none.
        var newest: Date
        var hashes: Set<String> = []
    }

    private let logger = Logger.sync
    private let folders: PExternalSaveFolderStore
    private let owners: PExternalSaveOwnerStore
    private let waitingSaves: PWaitingExternalSaveStore
    private let saveStore: PSaveStore
    private let listServerSaves: PListServerSavesUseCase
    private let uploadSave: PUploadSaveUseCase
    private let recordRun: PRecordSaveSyncRunUseCase
    private let syncDevice: PSyncDeviceRepository
    private let serverData: PServerDataScope
    private let activity: ExternalSaveActivity

    init(
        folders: PExternalSaveFolderStore,
        owners: PExternalSaveOwnerStore,
        waitingSaves: PWaitingExternalSaveStore,
        saveStore: PSaveStore,
        listServerSaves: PListServerSavesUseCase,
        uploadSave: PUploadSaveUseCase,
        recordRun: PRecordSaveSyncRunUseCase,
        syncDevice: PSyncDeviceRepository,
        serverData: PServerDataScope,
        activity: ExternalSaveActivity = .shared
    ) {
        self.folders = folders
        self.owners = owners
        self.waitingSaves = waitingSaves
        self.saveStore = saveStore
        self.listServerSaves = listServerSaves
        self.uploadSave = uploadSave
        self.recordRun = recordRun
        self.syncDevice = syncDevice
        self.serverData = serverData
        self.activity = activity
    }

    func upload(
        scans: [ExternalEmulatorID: ExternalSaveScan], deviceId: String
    ) async -> [ExternalEmulatorID: [ExternalSaveOutcome]] {
        var (candidates, outcomes) = collect(scans)
        if !activity.isRunning {
            for save in waitingSaves.all() where serverData.canSync(romId: save.romId) {
                if let found = candidates[save.id], found.save.modifiedAt >= save.modifiedAt { continue }
                candidates[save.id] = Candidate(save: save, file: nil)
            }
        }
        for (emulator, results) in await send(Array(candidates.values), deviceId: deviceId) {
            outcomes[emulator, default: []] += results
        }
        return outcomes
    }

    func hold(scans: [ExternalEmulatorID: ExternalSaveScan]) -> [ExternalEmulatorID: [ExternalSaveOutcome]] {
        var (candidates, outcomes) = collect(scans)
        for save in waitingSaves.all() {
            guard let found = candidates[save.id], found.save.modifiedAt <= save.modifiedAt else { continue }
            candidates[save.id] = Candidate(save: save, file: nil)
        }
        for candidate in candidates.values {
            outcomes[candidate.save.emulator, default: []].append(keep(candidate))
        }
        return outcomes
    }

    /// The newest state of every save that is this account's.
    private func collect(
        _ scans: [ExternalEmulatorID: ExternalSaveScan]
    ) -> (candidates: [String: Candidate], outcomes: [ExternalEmulatorID: [ExternalSaveOutcome]]) {
        var outcomes: [ExternalEmulatorID: [ExternalSaveOutcome]] = [:]
        var candidates: [String: Candidate] = [:]
        for (emulator, scan) in scans {
            guard !scan.matched.isEmpty, let grant = folders.grantedFolder(for: emulator) else { continue }
            outcomes[emulator] = []
            for file in scan.matched where serverData.canSync(romId: file.romId) {
                guard owners.isOwn(file, in: emulator) else {
                    outcomes[emulator]?.append(.notOwn)
                    continue
                }
                owners.claim(file, in: emulator)
                let save = ExternalSaveCopy(
                    romId: file.romId, emulator: emulator, fileName: file.fileName, modifiedAt: file.modifiedAt
                )
                if let found = candidates[save.id], found.save.modifiedAt >= save.modifiedAt { continue }
                candidates[save.id] = Candidate(save: save, file: (file.url, grant))
            }
        }
        return (candidates, outcomes)
    }

    func retryWaiting() async {
        let saves = waitingSaves.all().filter { serverData.canSync(romId: $0.romId) }
        guard !saves.isEmpty, !activity.isRunning, let deviceId = await syncDevice.deviceId() else { return }
        let outcomes = await send(saves.map { Candidate(save: $0, file: nil) }, deviceId: deviceId).values.flatMap { $0 }
        // Nothing has changed, so the last run still says it best.
        guard outcomes.contains(where: { $0 != .waiting }), (try? serverData.checkSignIn()) != nil else { return }
        let waiting = outcomes.filter { $0 == .waiting }.count
        recordRun.execute(SaveSyncOutcome(
            date: Date(),
            uploaded: outcomes.filter { $0 == .uploaded }.count,
            downloaded: 0,
            conflicts: outcomes.filter { $0 == .conflict }.count,
            failed: outcomes.filter { if case .failed = $0 { return true } else { return false } }.count + waiting,
            failureReason: waiting > 0 ? SaveSyncReport.waitingText(waiting) : nil
        ))
    }

    // MARK: - Sending

    /// The newest state of a game goes first. Once it is up there, an older one
    /// from another app or file is no longer newer than the server's.
    private func send(_ candidates: [Candidate], deviceId: String) async -> [ExternalEmulatorID: [ExternalSaveOutcome]] {
        let isFirst = !activity.isRunning
        activity.isRunning = true
        defer { if isFirst { activity.isRunning = false } }

        var outcomes: [ExternalEmulatorID: [ExternalSaveOutcome]] = [:]
        var onServer: [Int: ServerSaves] = [:]
        var unanswered: Set<Int> = []
        for candidate in candidates.sorted(by: { $0.save.modifiedAt > $1.save.modifiedAt }) {
            let romId = candidate.save.romId
            if onServer[romId] == nil, !unanswered.contains(romId) {
                do {
                    onServer[romId] = try await serverSaves(romId: romId)
                } catch {
                    logger.warning("No answer about the saves of ROM \(romId): \(error.localizedDescription)")
                    unanswered.insert(romId)
                }
            }
            // Asking can take long enough to sign in elsewhere.
            guard serverData.canSync(romId: romId) else { continue }
            let outcome = await send(candidate, onServer: onServer[romId], deviceId: deviceId)
            if outcome == .uploaded { onServer[romId]?.newest = .distantFuture }
            outcomes[candidate.save.emulator, default: []].append(outcome)
        }
        return outcomes
    }

    private func serverSaves(romId: Int) async throws -> ServerSaves {
        let saves = try await listServerSaves.execute(romId: romId)
        return ServerSaves(
            newest: saves.map(\.updatedAt).max() ?? .distantPast, hashes: Set(saves.compactMap(\.contentHash))
        )
    }

    private func send(_ candidate: Candidate, onServer: ServerSaves?, deviceId: String) async -> ExternalSaveOutcome {
        let save = candidate.save
        if let onServer, save.modifiedAt <= onServer.newest {
            retireWaitingCopy(of: save, hashesOnServer: onServer.hashes)
            return .notNewer
        }
        let name = "\(save.emulator.emulator.displayName): "
        guard let onServer else { return keep(candidate) }
        let data: Data
        do {
            data = try read(candidate)
        } catch {
            return .failed(name + "could not read \(save.fileName) (\(error.localizedDescription))")
        }

        do {
            try await upload(save, data: data, newestOnServer: onServer.newest, deviceId: deviceId)
        } catch APIClientError.conflict {
            return .conflict
        } catch APIClientError.invalidResponse(let status, let message) where (400..<500).contains(status) {
            return .failed(name + "upload of \(save.fileName) failed (\(message))")
        } catch {
            logger.warning("Upload of an external save did not get through: \(error.localizedDescription)")
            return keep(candidate, data: data)
        }
        removeWaitingCopy(of: save)
        return .uploaded
    }

    /// The server refuses when its save has changed since this device last
    /// synced it. It may have changed long ago, so that is only overridden when
    /// its newest save is still the one this file was compared with.
    private func upload(_ save: ExternalSaveCopy, data: Data, newestOnServer: Date, deviceId: String) async throws {
        do {
            try await upload(save, data: data, deviceId: deviceId, overwrite: false)
        } catch APIClientError.conflict(let message) {
            let newest = try await serverSaves(romId: save.romId).newest
            guard newest == newestOnServer, serverData.canSync(romId: save.romId) else {
                throw APIClientError.conflict(message)
            }
            try await upload(save, data: data, deviceId: deviceId, overwrite: true)
        }
    }

    private func upload(_ save: ExternalSaveCopy, data: Data, deviceId: String, overwrite: Bool) async throws {
        _ = try await uploadSave.execute(
            romId: save.romId,
            emulator: save.emulator.rawValue,
            slot: SaveSlot.battery,
            deviceId: deviceId,
            sessionId: nil,
            autocleanup: true,
            overwrite: overwrite,
            fileName: save.fileName,
            fileData: data,
            screenshotData: nil
        )
    }

    // MARK: - Waiting copies

    private func read(_ candidate: Candidate) throws -> Data {
        guard let file = candidate.file else { return try waitingSaves.data(of: candidate.save) }
        return try file.grant.withAccess { _ in try Data(contentsOf: file.url) }
    }

    /// The app may write over its file before the server is back.
    private func keep(_ candidate: Candidate, data: Data? = nil) -> ExternalSaveOutcome {
        guard candidate.file != nil else { return .waiting }
        do {
            try waitingSaves.add(candidate.save, data: data ?? read(candidate))
            return .waiting
        } catch {
            return .failed("\(candidate.save.emulator.emulator.displayName): could not keep a copy of "
                + "\(candidate.save.fileName) (\(error.localizedDescription))")
        }
    }

    private func waitingCopy(notNewerThan save: ExternalSaveCopy) -> ExternalSaveCopy? {
        waitingSaves.all().first { $0.id == save.id && $0.modifiedAt <= save.modifiedAt }
    }

    /// The server has moved on, but the copy may be the only one of its state.
    private func retireWaitingCopy(of save: ExternalSaveCopy, hashesOnServer: Set<String>) {
        guard let copy = waitingCopy(notNewerThan: save) else { return }
        do {
            let data = try waitingSaves.data(of: copy)
            if !hashesOnServer.contains(SaveContentHash.of(data)) {
                try saveStore.backupBattery(romId: copy.romId, data: data, origin: .local)
            }
            try waitingSaves.remove(copy)
        } catch {
            logger.warning("Could not move a waiting save to the backups: \(error.localizedDescription)")
        }
    }

    private func removeWaitingCopy(of save: ExternalSaveCopy) {
        guard let copy = waitingCopy(notNewerThan: save) else { return }
        do {
            try waitingSaves.remove(copy)
        } catch {
            logger.warning("Could not remove a sent save: \(error.localizedDescription)")
        }
    }
}
