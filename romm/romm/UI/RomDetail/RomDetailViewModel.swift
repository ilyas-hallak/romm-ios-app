//
//  RomDetailViewModel.swift
//  romm
//
//  Created by Ilyas Hallak on 06.08.25.
//

import Foundation
import Observation

/// Wrapper so the "Open In…" share sheet can be presented via `.sheet(item:)`.
struct ShareURLsItem: Identifiable {
    let id = UUID()
    let urls: [URL]
    let tempDirectory: URL?
}

@Observable
@MainActor
class RomDetailViewModel {
    var romDetails: RomDetails?
    var isLoading: Bool = false
    var errorMessage: String?
    var actualFavoriteStatus: Bool = false // True favorite status from Collections API
    /// The ROM `actualFavoriteStatus` belongs to, so a failed check never reuses another ROM's value.
    private var actualFavoriteStatusRomId: Int?
    var manual: Manual?
    var manualPDFData: Data?
    var isLoadingManual: Bool = false
    var romCollectionsCount: Int = 0
    var originalRomDetails: RomDetails? = nil // Store original ROM with all siblings
    var siblingDetails: [Int: String] = [:] // Cache sibling names (id -> display name)
    var saves: [SaveSchema] = []
    var states: [StateSchema] = []
    var isLoadingSaves: Bool = false
    var isLoadingStates: Bool = false

    // Emulator
    var showingEmulator: Bool = false
    var canPlayEmulator: Bool = false
    var showingEmulatorFeatureHint: Bool = false
    var launchDecision: LaunchDecision? = nil
    let offlineSaveGate: OfflineSaveGate
    var isLaunchingEmulator: Bool = false

    // Local download (playing happens in the Downloads tab)
    var isDownloaded: Bool = false
    var downloadError: String? = nil
    var shareItem: ShareURLsItem? = nil
    var showAddedToast: Bool = false

    /// Play destination and handoff state, shared with every other screen that
    /// offers Play so the target setting means the same thing everywhere.
    let externalPlay = ExternalPlayCoordinator()

    /// Shared, app-wide download queue. Downloads keep running after this screen
    /// is dismissed; the queue is viewable from the Downloads tab. Defaults to
    /// the app-wide instance; tests inject one built from fakes instead.
    let downloadQueue: DownloadQueueManager

    /// Combined button state from on-disk status and the live queue.
    enum DownloadButtonState: Equatable {
        case idle
        case queued
        /// Progress 0...1 (nil when the size is unknown) and the current rate.
        case downloading(Double?, Double?)
        case downloaded
        case failed
    }

    func downloadButtonState(forRomId id: Int) -> DownloadButtonState {
        if isDownloaded { return .downloaded }
        switch downloadQueue.status(forRomId: id) {
        case .queued: return .queued
        case .downloading(let progress, let bytesPerSecond): return .downloading(progress, bytesPerSecond)
        // Filing the ROM away is the tail end of the download, so the button
        // keeps showing a full bar rather than a state of its own.
        case .finalizing: return .downloading(1, nil)
        case .finished: return .downloaded
        case .failed: return .failed
        // A cancelled download leaves the ROM off the device, so the button
        // offers it again.
        case .cancelled: return .idle
        case nil: return .idle
        }
    }

    private let logger = Logger.viewModel

    private let apiClient: PRommAPIClient
    private let getRomDetailsUseCase: GetRomDetailsUseCase
    private let toggleRomFavoriteUseCase: ToggleRomFavoriteUseCase
    private let checkRomFavoriteStatusUseCase: CheckRomFavoriteStatusUseCase
    private let loadManualUseCase: LoadManualUseCase
    private let getCollectionsUseCase: GetCollectionsUseCase
    private let platformEngineSupport: PPlatformEngineSupport
    private let launchEmulatorUseCase: PLaunchEmulatorUseCase
    private let updateLastPlayedUseCase: PUpdateLastPlayedUseCase
    private let recordLocalLastPlayedUseCase: PRecordLocalLastPlayedUseCase
    private let getDownloadedROMUseCase: PGetDownloadedROMUseCase
    private let getROMShareFilesUseCase: PGetROMShareFilesUseCase

    init(
        factory: PDependencyFactory = DefaultDependencyFactory.shared,
        downloadQueue: DownloadQueueManager = .shared
    ) {
        self.downloadQueue = downloadQueue
        self.apiClient = factory.apiClient
        self.getRomDetailsUseCase = factory.makeGetRomDetailsUseCase()
        self.toggleRomFavoriteUseCase = factory.makeToggleRomFavoriteUseCase()
        self.checkRomFavoriteStatusUseCase = factory.makeCheckRomFavoriteStatusUseCase()
        self.loadManualUseCase = factory.makeLoadManualUseCase()
        self.getCollectionsUseCase = factory.makeGetCollectionsUseCase()
        self.platformEngineSupport = factory.makePlatformEngineSupport()
        self.launchEmulatorUseCase = factory.makeLaunchEmulatorUseCase()
        self.offlineSaveGate = OfflineSaveGate(factory: factory)
        self.updateLastPlayedUseCase = factory.makeUpdateLastPlayedUseCase()
        self.recordLocalLastPlayedUseCase = factory.makeRecordLocalLastPlayedUseCase()
        self.getDownloadedROMUseCase = factory.makeGetDownloadedROMUseCase()
        self.getROMShareFilesUseCase = factory.makeGetROMShareFilesUseCase()
    }
    
    func loadRomDetails(romId: Int) async {
        guard !isLoading else { return }
        
        isLoading = true
        errorMessage = nil
        
        do {
            // Load ROM details, favorite status, and collections in parallel
            async let detailsTask = getRomDetailsUseCase.execute(romId: romId)
            async let favoriteStatusTask = checkRomFavoriteStatusUseCase.execute(romId: romId)
            async let collectionsTask = getCollectionsUseCase.execute()
            
            let (details, collections) = try await (detailsTask, collectionsTask)

            show(details)

            // A failed check shouldn't read as "not favourite": keep the last known
            // status, but only if it belongs to this ROM and not to a sibling.
            do {
                actualFavoriteStatus = try await favoriteStatusTask
                actualFavoriteStatusRomId = romId
            } catch {
                if actualFavoriteStatusRomId == romId {
                    logger.error("Error checking favorite status, keeping last known value: \(error)")
                } else {
                    actualFavoriteStatus = false
                    actualFavoriteStatusRomId = romId
                    logger.error("Error checking favorite status, defaulting to false: \(error)")
                }
            }

            // Store original ROM details with siblings if this is the first load
            if originalRomDetails == nil {
                originalRomDetails = details
                // Pre-load sibling details for better UX
                await loadSiblingDetails()
            }
            
            // Count how many collections contain this ROM
            romCollectionsCount = collections.filter { $0.romIds.contains(romId) }.count

            // Check emulator support
            checkEmulatorSupport()

            isLoading = false

            logger.info("Loaded ROM details for \(details.name) - Favorite: \(actualFavoriteStatus), Collections: \(romCollectionsCount), Emulator: \(canPlayEmulator)")
        } catch {
            isLoading = false
            errorMessage = error.localizedDescription
            logger.error("Error loading ROM details: \(error)")
        }
    }
    
    func toggleFavorite(originalRom: Rom) {
        logger.debug("Toggling favorite for ROM \(originalRom.id): \(originalRom.name)")

        Task { @MainActor in
            do {
                // Use the actual favorite status from Collections API
                let currentFavoriteState = actualFavoriteStatus
                let romId = romDetails?.id ?? originalRom.id

                let newFavoriteState = !currentFavoriteState
                logger.debug("Current favorite state: \(currentFavoriteState) -> New state: \(newFavoriteState)")

                try await toggleRomFavoriteUseCase.execute(
                    romId: romId,
                    isFavorite: newFavoriteState
                )

                logger.info("Successfully toggled favorite state")

                // Update the actual favorite status
                actualFavoriteStatus = newFavoriteState
                actualFavoriteStatusRomId = romId

                // Also update the romDetails if available
                if let romDetails = romDetails {
                    self.romDetails = RomDetails(
                        id: romDetails.id,
                        name: romDetails.name,
                        fileName: romDetails.fileName,
                        fsNameNoExt: romDetails.fsNameNoExt,
                        fsName: romDetails.fsName,
                        summary: romDetails.summary,
                        urlCover: romDetails.urlCover,
                        coverURLSmall: romDetails.coverURLSmall,
                        coverURLLarge: romDetails.coverURLLarge,
                        platformId: romDetails.platformId,
                        isFavourite: newFavoriteState,
                        hasRetroAchievements: romDetails.hasRetroAchievements,
                        retroAchievementsGameId: romDetails.retroAchievementsGameId,
                        retroAchievements: romDetails.retroAchievements,
                        genre: romDetails.genre,
                        developer: romDetails.developer,
                        publisher: romDetails.publisher,
                        releaseDate: romDetails.releaseDate,
                        pathManual: romDetails.pathManual,
                        sizeBytes: romDetails.sizeBytes,
                        sha1Hash: romDetails.sha1Hash,
                        md5Hash: romDetails.md5Hash,
                        crcHash: romDetails.crcHash,
                        franchises: romDetails.franchises,
                        companies: romDetails.companies,
                        gameModes: romDetails.gameModes,
                        ageRatings: romDetails.ageRatings,
                        averageRating: romDetails.averageRating,
                        platformDisplayName: romDetails.platformDisplayName,
                        siblings: romDetails.siblings
                    )
                }

            } catch {
                logger.error("Error toggling favorite: \(error)")
                errorMessage = error.localizedDescription
            }
        }
    }
    
    func loadManual(for romId: Int) async {
        guard !isLoadingManual else { return }
        
        isLoadingManual = true
        
        do {
            let loaded = try await loadManualUseCase.execute(for: romId)
            // Load PDF data
            let pdfData = loaded == nil ? nil : try await loadManualUseCase.getManualPDFData(for: romId)
            guard isStillShown(romId) else {
                isLoadingManual = false
                return
            }
            manual = loaded
            
            if manual != nil {
                
                // Validate PDF data
                if let data = pdfData, !data.isEmpty {
                    // Check if data starts with PDF magic bytes
                    let pdfHeader = data.prefix(4)
                    if pdfHeader.starts(with: Data([0x25, 0x50, 0x44, 0x46])) { // "%PDF"
                        manualPDFData = data
                        logger.info("PDF data validated - Size: \(data.count) bytes")
                    } else {
                        logger.warning("Invalid PDF data - Header: \(pdfHeader.map { String(format: "%02x", $0) }.joined())")
                        manualPDFData = nil
                    }
                } else {
                    logger.warning("Empty or nil PDF data")
                    manualPDFData = nil
                }
            }
            
            isLoadingManual = false
            logger.info("Loaded manual for ROM \(romId) - Available: \(manual != nil)")
        } catch {
            isLoadingManual = false
            logger.error("Error loading manual: \(error)")
            manualPDFData = nil
            // Don't set error message for manual loading, just log it
        }
    }
    
    func loadSaves(for romId: Int) async {
        guard !isLoadingSaves else { return }
        
        isLoadingSaves = true
        
        do {
            let loaded = try await apiClient.getSaves(romId: romId).sorted { $0.updatedAt > $1.updatedAt }
            isLoadingSaves = false
            guard isStillShown(romId) else { return }
            saves = loaded
            logger.info("Loaded \(saves.count) saves for ROM \(romId)")
        } catch {
            isLoadingSaves = false
            logger.error("Error loading saves: \(error)")
            saves = []
        }
    }
    
    func loadStates(for romId: Int) async {
        guard !isLoadingStates else { return }
        
        isLoadingStates = true
        
        do {
            let loaded = try await apiClient.getStates(romId: romId).sorted { $0.updatedAt > $1.updatedAt }
            isLoadingStates = false
            guard isStillShown(romId) else { return }
            states = loaded
            logger.info("Loaded \(states.count) states for ROM \(romId)")
        } catch {
            isLoadingStates = false
            logger.error("Error loading states: \(error)")
            states = []
        }
    }
    
    func clearError() {
        errorMessage = nil
    }
    
    func switchToSibling(_ siblingId: Int?) async {
        guard let siblingId = siblingId else {
            // Switch back to original ROM
            if let originalDetails = originalRomDetails {
                show(originalDetails)
                // The favorite and collections still belong to the sibling.
                await loadRomDetails(romId: originalDetails.id)
            }
            return
        }

        await loadRomDetails(romId: siblingId)
    }

    /// The version picked on the screen. Every version is a ROM of its own on
    /// the server, so downloads, saves and states have to go by its id.
    func selectedVersion(of rom: Rom) -> Rom {
        guard let romDetails else { return rom }
        return Rom(
            id: romDetails.id,
            name: romDetails.name,
            slug: rom.slug,
            summary: romDetails.summary,
            platformId: romDetails.platformId,
            urlCover: romDetails.urlCover,
            coverURLSmall: romDetails.coverURLSmall,
            coverURLLarge: romDetails.coverURLLarge,
            releaseYear: rom.releaseYear,
            isFavourite: romDetails.isFavourite,
            hasRetroAchievements: romDetails.hasRetroAchievements,
            isPlayable: rom.isPlayable,
            sizeBytes: romDetails.sizeBytes,
            createdAt: rom.createdAt,
            rating: rom.rating,
            languages: rom.languages,
            regions: rom.regions,
            fileName: romDetails.fsName ?? romDetails.fileName ?? romDetails.name,
            platformSlug: rom.platformSlug,
            siblingIds: romDetails.siblings.map(\.id)
        )
    }

    /// Drops what was loaded for another version, so it is not shown for this one.
    private func show(_ details: RomDetails) {
        if let shownId = romDetails?.id, shownId != details.id {
            manual = nil
            manualPDFData = nil
            saves = []
            states = []
        }
        romDetails = details
        refreshDownloadState(romId: details.id)
    }

    /// A slow answer can arrive after the user has switched to another version.
    private func isStillShown(_ romId: Int) -> Bool {
        romDetails.map { $0.id == romId } ?? true
    }
    
    var availableRomOptions: [(id: Int, name: String)] {
        // Use original ROM details to always show the complete sibling list
        guard let originalDetails = originalRomDetails else { return [] }
        
        var options: [(id: Int, name: String)] = []
        
        // Add original ROM as first option - use fsName (with extension) if available
        let originalRomDisplayName = originalDetails.fsName ?? originalDetails.fsNameNoExt ?? originalDetails.name
        options.append((originalDetails.id, originalRomDisplayName))
        
        // Add siblings - use cached details or fallback to basic info
        for sibling in originalDetails.siblings {
            let displayName = siblingDetails[sibling.id] ?? sibling.displayNameWithExtension
            options.append((sibling.id, displayName))
        }
        
        return options
    }
    
    var currentRomName: String {
        guard let romDetails = romDetails else { return "-" }
        
        // Use fsName (with extension) for distinction, fallback to fsNameNoExt, then name
        return romDetails.fsName ?? romDetails.fsNameNoExt ?? romDetails.name
    }
    
    private func loadSiblingDetails() async {
        guard let originalDetails = originalRomDetails else { return }

        // Load details for each sibling to get their specific names
        for sibling in originalDetails.siblings {
            if siblingDetails[sibling.id] == nil {
                do {
                    let details = try await getRomDetailsUseCase.execute(romId: sibling.id)
                    let displayName = details.fsName ?? details.fsNameNoExt ?? details.name
                    siblingDetails[sibling.id] = displayName
                } catch {
                    // Fallback to sibling's own display name if API call fails
                    siblingDetails[sibling.id] = sibling.displayNameWithExtension
                }
            }
        }
    }

    // MARK: - Emulator

    func checkEmulatorSupport() {
        guard let platformSlug = romDetails?.platformDisplayName else {
            canPlayEmulator = false
            return
        }

        canPlayEmulator = platformEngineSupport.isEmulationAvailable(for: platformSlug)
        logger.debug("Emulator support for '\(platformSlug)': \(canPlayEmulator)")
    }

    func launchEmulator(rom: Rom) async {
        guard let decision = await resolveLaunch(rom: rom) else { return }
        present(decision, rom: rom)
    }

    /// Picks the engine without presenting anything, so callers can tell whether
    /// offering a resume makes sense at all.
    func resolveLaunch(rom: Rom) async -> LaunchDecision? {
        logger.debug("Play tapped for ROM \(rom.id)")
        guard ExperimentalFeatureSettings.shared.isEmulatorEnabled else {
            logger.info("Experimental emulator disabled, showing hint")
            showingEmulatorFeatureHint = true
            return nil
        }

        isLaunchingEmulator = true
        let result = await launchEmulatorUseCase.execute(rom: rom)

        switch result {
        case .success(let decision):
            guard await offlineSaveGate.mayStart(decision, romId: rom.id) else {
                isLaunchingEmulator = false
                return nil
            }
            return decision
        case .failure(let error):
            logger.error("Failed to launch emulator: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
            isLaunchingEmulator = false
            return nil
        }
    }

    func present(_ decision: LaunchDecision, rom: Rom) {
        logger.info("Launching emulator for ROM: \(rom.name) — decision: \(String(describing: decision))")
        self.launchDecision = decision
        markPlayed(romId: rom.id)
    }

    /// Stamps the local "last played" time so the Downloads sort stays current
    /// offline, and reports the play to the server, best effort.
    private func markPlayed(romId: Int) {
        try? recordLocalLastPlayedUseCase.execute(romId: romId)
        Task { [updateLastPlayedUseCase, logger] in
            do {
                try await updateLastPlayedUseCase.execute(romId: romId)
            } catch {
                logger.warning("Failed to update last_played for ROM \(romId): \(error)")
            }
        }
    }

    func emulatorPresentationDidEnd() {
        isLaunchingEmulator = false
    }

    // MARK: - Local Download

    /// Refreshes whether this ROM is already downloaded to the device.
    func refreshDownloadState(romId: Int) {
        isDownloaded = (try? getDownloadedROMUseCase.execute(romId: romId)) != nil
    }

    /// Adds the ROM to the shared download queue and shows a brief confirmation.
    /// The actual transfer runs in `DownloadQueueManager`, so the user can leave
    /// this screen and watch progress from the Downloads tab.
    func downloadROM(rom: Rom) {
        guard !isDownloaded else { return }
        downloadQueue.enqueue(rom: rom)
        showAddedToast = true
    }

    /// Stops the queued or running download of this ROM. The queue keeps a
    /// cancelled row behind, which the Downloads tab shows until it is cleared.
    func cancelDownload(romId: Int) {
        downloadQueue.cancel(id: romId)
    }

    /// What the download button's tap should do next, and whether the view
    /// still owes the flight animation. That animation needs view geometry
    /// (the button's frame, the tab bar's state), so the view model only says
    /// whether it started, never how it looks.
    enum DownloadButtonTapResult: Equatable {
        case startedDownload
        case ignored
    }

    /// Runs a button tap through the same decision its state came from: a
    /// queued or running download is cancelled, a finished one is left alone,
    /// anything else starts (or retries) the download.
    func downloadButtonTapped(rom: Rom) -> DownloadButtonTapResult {
        switch downloadButtonState(forRomId: rom.id) {
        case .queued, .downloading:
            cancelDownload(romId: rom.id)
            return .ignored
        case .downloaded:
            return .ignored
        case .idle, .failed:
            downloadROM(rom: rom)
            return .startedDownload
        }
    }

    /// Prepares the downloaded ROM files for the iOS share sheet ("Open In…").
    func prepareOpenIn(romId: Int) {
        do {
            let resolved = try getDownloadedROMUseCase.execute(romId: romId)
            let result = getROMShareFilesUseCase.execute(rom: resolved.rom)
            guard !result.files.isEmpty else {
                downloadError = "No files available to open."
                return
            }
            shareItem = ShareURLsItem(urls: result.files, tempDirectory: result.tempDirectory)
        } catch {
            downloadError = error.localizedDescription
        }
    }

    /// Dismisses the share sheet.
    ///
    /// The temp copy is deliberately left behind: apps that open documents in
    /// place (RetroArch) still read from it while importing, and deleting it here
    /// would truncate the import. `GetROMShareFilesUseCase` collects old copies on
    /// the next share instead.
    func cleanupShareTemp() {
        shareItem = nil
    }

    // MARK: - External Emulator

    /// True when Play hands the ROM to another app instead of emulating it here.
    ///
    /// Delegates rather than reading the preference itself, since the downloads
    /// list asks the same question and both have to answer it the same way.
    var playsExternally: Bool { externalPlay.playsExternally }

    /// Re-reads the Play destination, e.g. after coming back from settings.
    func refreshPlayTarget() {
        externalPlay.refreshPlayTarget()
    }

    /// Routes a Play tap to the configured external emulator.
    ///
    /// - Returns: false when the built-in emulator should take over instead.
    func playExternally(rom: Rom) async -> Bool {
        let handled = await externalPlay.play(romId: rom.id)
        // The coordinator has no UI of its own, so its failures surface through
        // this screen's existing error alert.
        if let error = externalPlay.errorMessage {
            errorMessage = error
            externalPlay.errorMessage = nil
        }
        return handled
    }
}
