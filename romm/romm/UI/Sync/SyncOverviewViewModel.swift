import Foundation

@Observable
@MainActor
final class SyncOverviewViewModel {

    enum State {
        case idle
        case loading
        case loaded(SyncPreview)
        case failed(SyncPreviewError)
    }

    private(set) var state: State = .idle

    /// Names for the ROMs an operation refers to, resolved from what this device
    /// has downloaded. Asking the server per row would cost a round trip each.
    private(set) var romNames: [Int: String] = [:]

    /// What was found in each external app's folder, keyed by app. Apart from
    /// `state`, since a granted folder is readable whether the server answers.
    private(set) var externalScans: [ExternalEmulatorID: ExternalSaveScan] = [:]

    /// Saves of other apps the server could not be asked about, newest first.
    private(set) var waitingSaves: [ExternalSaveCopy] = []
    /// Saves of other apps that may belong to another account.
    private(set) var notOwnSaves: [ExternalEmulatorID: [ExternalSaveFile]] = [:]

    /// Set once a run finishes, cleared again the next time one starts.
    private(set) var lastSyncReport: SaveSyncReport?
    private(set) var isSyncing = false

    /// Games left out of every sync because their server is not known.
    private(set) var unassignedGameCount = 0

    private let matchLocalGames: PMatchLocalGamesUseCase
    private let assignLocalGame: PAssignLocalGameUseCase
    private let previewUseCase: PSyncPreviewUseCase
    private let getDownloadedROM: PGetDownloadedROMUseCase
    private let scanExternalSaves: PScanExternalSavesUseCase
    private let setupStore: PExternalEmulatorSetupStore
    private let syncRunner: PSaveSyncRunner
    private let waitingExternalSaves: PWaitingExternalSaveStore
    private let externalSaveOwners: PExternalSaveOwnerStore

    init(factory: PDependencyFactory = DefaultDependencyFactory.shared) {
        self.matchLocalGames = factory.makeMatchLocalGamesUseCase()
        self.assignLocalGame = factory.makeAssignLocalGameUseCase()
        self.previewUseCase = factory.makeSyncPreviewUseCase()
        self.getDownloadedROM = factory.makeGetDownloadedROMUseCase()
        self.scanExternalSaves = factory.makeScanExternalSavesUseCase()
        self.setupStore = factory.externalEmulatorSetupStore
        self.syncRunner = factory.makeSaveSyncRunner()
        self.waitingExternalSaves = factory.makeWaitingExternalSaveStore()
        self.externalSaveOwners = factory.externalSaveOwnerStore
    }

    /// Starts in a given state, for previews: every state this screen shows
    /// needs a server that is in it. Loading only runs from `.idle`.
    init(
        showing state: State,
        romNames: [Int: String] = [:],
        externalScans: [ExternalEmulatorID: ExternalSaveScan] = [:],
        factory: PDependencyFactory = DefaultDependencyFactory.shared
    ) {
        self.matchLocalGames = factory.makeMatchLocalGamesUseCase()
        self.assignLocalGame = factory.makeAssignLocalGameUseCase()
        self.previewUseCase = factory.makeSyncPreviewUseCase()
        self.getDownloadedROM = factory.makeGetDownloadedROMUseCase()
        self.scanExternalSaves = factory.makeScanExternalSavesUseCase()
        self.setupStore = factory.externalEmulatorSetupStore
        self.syncRunner = factory.makeSaveSyncRunner()
        self.waitingExternalSaves = factory.makeWaitingExternalSaveStore()
        self.externalSaveOwners = factory.externalSaveOwnerStore
        self.state = state
        self.romNames = romNames
        self.externalScans = externalScans
    }

    /// The apps this screen reports on: set up, and with a locatable save
    /// layout. Anything else would be a source the user cannot act on here.
    var externalSources: [ExternalEmulatorID] {
        setupStore.configuredEmulators().filter { $0.emulator.saveLayout != nil }
    }

    var isLoading: Bool {
        if case .loading = state { return true }
        return false
    }

    var preview: SyncPreview? {
        if case .loaded(let preview) = state { return preview }
        return nil
    }

    /// Whether "Sync Now" has anything to try. A loaded plan is enough on its
    /// own: `SaveSyncRunner.run` always syncs save states for every ROM this
    /// device holds anything for regardless of the plan (states are never
    /// part of it, see `SyncPreviewUseCase`), so a battery-only plan that is
    /// already up to date with no matching external file can still turn up
    /// state work. A run that truly finds nothing to do is harmless, the
    /// report just says so.
    var canSyncNow: Bool {
        offersSyncNow && !isSyncing
    }

    /// Also without an answer from the server: other apps' saves are then kept
    /// for later.
    var offersSyncNow: Bool { preview != nil || isServerSilent }

    private var isServerSilent: Bool {
        guard case .failed(let error) = state else { return false }
        switch error {
        case .negotiationFailed, .serverVersionUnknown, .deviceRegistrationFailed: return true
        case .notConnected, .serverTooOld, .notAssigned: return false
        }
    }

    /// One line describing what the last run did, or nil before any run.
    var lastSyncSummary: String? { lastSyncReport?.summaryText }

    /// What the last run did with one app's saves, for its row. Empty until a
    /// run actually had that app's files in hand: whether a file is newer than
    /// the server's copy is only known once the run has listed them.
    func lastSyncDetail(for emulator: ExternalEmulatorID) -> String {
        if let count = notOwnSaves[emulator]?.count, count > 0 {
            return String(localized: "\(count) not assigned")
        }
        let waiting = waitingSaves.filter { $0.emulator == emulator }.count
        if waiting > 0 {
            return String(localized: "\(waiting) waiting")
        }
        guard let outcome = lastSyncReport?.externalApps[emulator] else { return "" }
        if outcome.failed > 0 {
            return String(localized: "\(outcome.failed) failed")
        }
        if outcome.conflicts > 0 {
            return SaveSyncReport.conflictsLeft(outcome.conflicts)
        }
        if outcome.uploaded > 0 {
            return String(localized: "\(outcome.uploaded) uploaded")
        }
        return String(localized: "Up to date")
    }

    /// Whether the row should read as a warning: something went wrong, or a
    /// save stayed behind because the server refused it.
    func lastSyncNeedsAttention(for emulator: ExternalEmulatorID) -> Bool {
        if notOwnSaves[emulator]?.isEmpty == false || waitingSaves.contains(where: { $0.emulator == emulator }) { return true }
        guard let outcome = lastSyncReport?.externalApps[emulator] else { return false }
        return outcome.failed > 0 || outcome.conflicts > 0
    }

    /// The last run's failure messages, capped so one bad run cannot flood the
    /// screen. Empty when the last run had no failures, or there was no run yet.
    var lastSyncErrors: [String] { lastSyncReport?.cappedErrors ?? [] }

    /// Asks for a fresh plan first, then runs that one and reloads, so the
    /// screen reflects the new state rather than the one it was computed
    /// against.
    ///
    /// The plan on screen survives leaving and returning, so it can be hours
    /// old, and an upload now overrides the server's conflict guard (see
    /// `SaveSyncRunner`). Acting on a stale plan could therefore overwrite a
    /// save another device wrote in the meantime. Negotiating right before the
    /// run narrows that window to the run itself.
    func syncNow() async {
        guard canSyncNow else { return }
        isSyncing = true
        defer { isSyncing = false }

        // The failure is already on screen.
        guard let fresh = await negotiate() else {
            rescanExternalFolders()
            lastSyncReport = isServerSilent ? syncRunner.holdExternalSaves(externalScans) : nil
            refreshWaitingSaves()
            return
        }

        lastSyncReport = await syncRunner.run(preview: fresh, externalScans: externalScans, stateRomIds: nil)
        await load()
    }

    func load() async {
        // Local and quick, and still meaningful when the request below fails.
        rescanExternalFolders()

        state = .loading
        await matchLocalGames.execute()
        refreshUnassignedGames()
        _ = await negotiate()
    }

    func refreshUnassignedGames() {
        unassignedGameCount = assignLocalGame.unassignedGames().count
    }

    /// Asks the server what would change and puts the answer on screen.
    /// Returns nil when that failed, in which case `state` says why.
    private func negotiate() async -> SyncPreview? {
        do {
            let preview = try await previewUseCase.execute(romIds: nil)
            romNames.merge(resolveNames(for: preview)) { $1 }
            state = .loaded(preview)
            return preview
        } catch let error as SyncPreviewError {
            state = .failed(error)
        } catch {
            state = .failed(.negotiationFailed(error.localizedDescription))
        }
        return nil
    }

    func rescanExternalFolders() {
        externalScans = Dictionary(
            uniqueKeysWithValues: scanExternalSaves.executeForAllGranted().map { ($0.emulator, $0) }
        )
        notOwnSaves = externalScans.mapValues { scan in
            scan.matched.filter { !externalSaveOwners.isOwn($0, in: scan.emulator) }
        }
        refreshWaitingSaves()
    }

    func refreshWaitingSaves() {
        waitingSaves = waitingExternalSaves.all().sorted { $0.modifiedAt > $1.modifiedAt }
        for save in waitingSaves where romNames[save.romId] == nil {
            romNames[save.romId] = (try? getDownloadedROM.execute(romId: save.romId))?.rom.name
        }
    }

    /// From now on this save is synced with the signed in account.
    func claim(_ file: ExternalSaveFile, in emulator: ExternalEmulatorID) {
        externalSaveOwners.claim(file, in: emulator)
        notOwnSaves[emulator]?.removeAll { $0 == file }
    }

    /// The name to show for a ROM, falling back to its id for a save another
    /// device pushed for a game this one never downloaded.
    func displayName(forRom romId: Int) -> String {
        // As text, since interpolating the Int formats it for the locale and
        // turns 4711 into "4.711" in German.
        romNames[romId] ?? String(localized: "ROM \(String(romId))")
    }

    private func resolveNames(for preview: SyncPreview) -> [Int: String] {
        let romIds = Set(preview.operations.map { $0.romId })
        return romIds.reduce(into: [Int: String]()) { names, romId in
            if let resolved = try? getDownloadedROM.execute(romId: romId) {
                names[romId] = resolved.rom.name
            }
        }
    }
}
