import SwiftUI

/// A ROM whose engine is already resolved, waiting for the user's resume choice.
private struct PendingLaunch: Identifiable {
    let rom: DownloadedROM
    let decision: LaunchDecision

    var id: Int { rom.id }
}

/// The resume choice made in the pre-launch sheet, started once the sheet is gone.
private struct ChosenLaunch {
    let pending: PendingLaunch
    let resumeSlot: Int?
}

/// Shows list of ROMs for a specific platform
struct PlatformROMsListView: View {
    let platformName: String
    /// Read reactively from the parent's @Observable view model so the list
    /// updates after a delete — passing a snapshot `[DownloadedROM]` left the
    /// pushed detail view stuck on stale data while the parent reloaded.
    let viewModel: LocalDeviceDetailViewModel
    let onDelete: (DownloadedROM) -> Void

    private var roms: [DownloadedROM] {
        viewModel.romsByPlatform[platformName] ?? []
    }

    @State private var launchDecision: LaunchDecision?
    @State private var launchingRomId: Int?
    @State private var romPendingDelete: DownloadedROM?
    @State private var romPendingSync: DownloadedROM?
    @State private var detailRom: DownloadedROM?
    /// ROM awaiting a resume/new-game choice in the pre-launch sheet, together
    /// with the engine already resolved for it.
    @State private var romPendingLaunch: PendingLaunch?
    @State private var chosenLaunch: ChosenLaunch?
    /// Slot chosen in the pre-launch sheet; read by the emulator cover builder.
    @State private var pendingResumeSlot: Int?
    /// Files a Share swipe has staged, held here rather than in the swipe action
    /// so the presentation survives the row snapping shut.
    @State private var share: ShareROMViewModel
    /// Play destination and handoff state, the same object the ROM detail screen
    /// uses, so Play lands in the app the user picked from here as well.
    @State private var externalPlay: ExternalPlayCoordinator
    @State private var launchError: String?
    @State private var offlineSaveGate: OfflineSaveGate
    @State private var launchingRomName = ""
    private let factory: PDependencyFactory
    private let launchUseCase: PLaunchEmulatorUseCase
    private let updateLastPlayedUseCase: PUpdateLastPlayedUseCase
    private let recordLocalLastPlayedUseCase: PRecordLocalLastPlayedUseCase
    private let saveStore: PSaveStore

    init(platformName: String, viewModel: LocalDeviceDetailViewModel, onDelete: @escaping (DownloadedROM) -> Void, factory: PDependencyFactory = DefaultDependencyFactory.shared) {
        self.platformName = platformName
        self.viewModel = viewModel
        self.onDelete = onDelete
        self.factory = factory
        self.launchUseCase = factory.makeLaunchEmulatorUseCase()
        self._offlineSaveGate = State(initialValue: OfflineSaveGate(factory: factory))
        self.updateLastPlayedUseCase = factory.makeUpdateLastPlayedUseCase()
        self.recordLocalLastPlayedUseCase = factory.makeRecordLocalLastPlayedUseCase()
        self.saveStore = factory.saveStore
        _share = State(initialValue: factory.makeShareROMViewModel())
        _externalPlay = State(initialValue: ExternalPlayCoordinator(
            factory: factory,
            onPlayed: { [viewModel] romId in viewModel.markPlayedLocally(romId: romId) }
        ))
    }

    var body: some View {
        List {
            ForEach(roms) { rom in
                ROMCardRow(
                    rom: rom,
                    title: rom.title(among: roms),
                    isPlayable: canPlay(rom.platformSlug),
                    isLaunching: launchingRomId == rom.id,
                    isDisabled: launchingRomId != nil && launchingRomId != rom.id,
                    hasSaveGame: hasSaveGame(romId: rom.id),
                    hasSaveState: hasSaveState(romId: rom.id),
                    hasOpenConflict: saveStore.isBatteryUndecided(romId: rom.id),
                    lastSync: viewModel.lastSync(romId: rom.id),
                    onPlay: {
                        guard canPlay(rom.platformSlug), launchingRomId == nil else { return }
                        launchingRomId = rom.id
                        Task { await startPlay(rom: rom) }
                    },
                    onSync: { romPendingSync = rom },
                    onDetails: { detailRom = rom }
                )
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        romPendingDelete = rom
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
                .swipeActions(edge: .leading, allowsFullSwipe: false) {
                    ShareSwipeButton { share.prepareShare(rom: rom) }
                }
            }
        }
        .navigationTitle(viewModel.displayName(forPlatformName: platformName))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                sortMenu
            }
        }
        .navigationDestination(item: $detailRom) { rom in
            RomDetailView(rom: rom.toRom())
        }
        // A play from the detail screen only stamps the ROM on disk, so the
        // list has to reload to pick up the new "last played" sort position.
        .onChange(of: detailRom) { _, rom in
            if rom == nil { Task { await viewModel.loadDownloadedROMsAsync() } }
        }
        #if !APP_STORE
        .fullScreenCover(item: $launchDecision, onDismiss: {
            launchingRomId = nil
            pendingResumeSlot = nil
            OrientationLock.set(.portrait, rotateTo: .portrait)
        }) { decision in
            EmulatorRouterView(decision: decision, resumeSlot: pendingResumeSlot)
                .ignoresSafeArea()
        }
        .sheet(item: $romPendingLaunch, onDismiss: startChosenLaunch) { pending in
            PreLaunchSheet(
                romName: pending.rom.title(among: roms),
                romId: pending.rom.id,
                saveStore: saveStore
            ) { resumeSlot in
                chosenLaunch = ChosenLaunch(pending: pending, resumeSlot: resumeSlot)
                launchingRomId = pending.rom.id
                romPendingLaunch = nil
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        #endif
        .confirmationDialog(
            "Delete ROM?",
            isPresented: Binding(
                get: { romPendingDelete != nil },
                set: { if !$0 { romPendingDelete = nil } }
            ),
            titleVisibility: .visible,
            presenting: romPendingDelete
        ) { rom in
            Button("Delete \(rom.title(among: roms))", role: .destructive) {
                onDelete(rom)
                romPendingDelete = nil
            }
            Button("Cancel", role: .cancel) { romPendingDelete = nil }
        } message: { rom in
            Text("This will remove all files (\(rom.formattedSize)).")
        }
        .sheet(item: $romPendingSync) { rom in
            SyncSaveSheet(viewModel: factory.makeSyncSaveViewModel(rom: rom), onDismiss: { romPendingSync = nil }, factory: factory)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $share.shareSheetItem, onDismiss: share.cleanupTemporaryFiles) { item in
            ShareSheet(activityItems: item.urls)
        }
        .alert(
            "Can't Start Game",
            isPresented: Binding(get: { launchError != nil }, set: { if !$0 { launchError = nil } })
        ) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(launchError ?? "")
        }
        .alert("Files Not Found", isPresented: $share.showFileNotFoundAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The ROM files could not be found on this device. They may have been deleted or moved.")
        }
        // A settings change while this list is open has to be picked up, or Play
        // would still route to the previous target.
        .onAppear { externalPlay.refreshPlayTarget() }
        .externalPlayHandoff(externalPlay)
        .offlineSaveGate(offlineSaveGate, romName: launchingRomName)
    }

    /// The sort applies across every platform, chosen here since this is
    /// where its effect is actually visible: the platform overview above
    /// only groups by platform and never reorders within a group.
    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: Binding(
                get: { viewModel.sortOption },
                set: { viewModel.updateSortOption($0) }
            )) {
                ForEach(DownloadSortOption.allCases) { option in
                    Text(option.rawValue).tag(option)
                }
            }
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .accessibilityLabel("Sort Downloads")
    }

    private func hasSaveGame(romId: Int) -> Bool {
        saveStore.batteryModifiedAt(romId: romId) != nil
    }

    private func hasSaveState(romId: Int) -> Bool {
        if let states = try? saveStore.listStates(romId: romId), !states.isEmpty { return true }
        return false
    }

    /// Resolves the engine first: a ROM booting into the web emulator skips the
    /// resume choice, since only local cores can load a save state.
    private func startPlay(rom: DownloadedROM) async {
        // Where Play sends a game is one app-wide setting, so an external target
        // gets first refusal here just as it does on the ROM detail screen.
        if await externalPlay.play(romId: rom.id) {
            launchingRomId = nil
            return
        }

        let start = Date()
        let decision: LaunchDecision
        switch await launchUseCase.execute(rom: rom.toRom()) {
        case .success(let chosen):
            decision = chosen
        case .failure(let error):
            launchingRomId = nil
            launchError = error.localizedDescription
            return
        }

        launchingRomName = rom.title(among: roms)
        guard await offlineSaveGate.mayStart(decision, romId: rom.id) else {
            launchingRomId = nil
            return
        }

        if decision.supportsSaveStates, hasSaveState(romId: rom.id) {
            launchingRomId = nil
            romPendingLaunch = PendingLaunch(rom: rom, decision: decision)
            return
        }

        // Keep the card's spinner on screen long enough to read as feedback.
        let elapsed = Date().timeIntervalSince(start)
        let minVisible: TimeInterval = 0.45
        if elapsed < minVisible {
            try? await Task.sleep(nanoseconds: UInt64((minVisible - elapsed) * 1_000_000_000))
        }
        present(decision, rom: rom, resumeSlot: nil)
    }

    /// Presenting the emulator while the sheet is still dismissing swallows the
    /// cover, leaving Play stuck on "Launching" with the game running unseen.
    /// A sheet swiped away leaves nothing to start.
    private func startChosenLaunch() {
        guard let chosen = chosenLaunch else { return }
        chosenLaunch = nil
        present(chosen.pending.decision, rom: chosen.pending.rom, resumeSlot: chosen.resumeSlot)
    }

    private func present(_ decision: LaunchDecision, rom: DownloadedROM, resumeSlot: Int?) {
        // Set the slot before the decision so the cover builder reads it.
        pendingResumeSlot = resumeSlot
        launchDecision = decision
        // Stamped synchronously so the Downloads sort stays current even if the
        // server call below is slow or fails.
        try? recordLocalLastPlayedUseCase.execute(romId: rom.id)
        viewModel.markPlayedLocally(romId: rom.id)
        Task { [updateLastPlayedUseCase] in
            try? await updateLastPlayedUseCase.execute(romId: rom.id)
        }
    }

    /// An external app decides for itself what it can play, and it covers
    /// systems no built-in engine does, so the built-in support list must not
    /// gate Play when one is selected.
    private func canPlay(_ platformSlug: String) -> Bool {
        isPlatformSupported(platformSlug) || externalPlay.playsExternally
    }

    private func isPlatformSupported(_ platformSlug: String) -> Bool {
        #if APP_STORE
        // No built-in engine ships in this build, so Play only ever goes
        // through canPlay's externalPlay.playsExternally fallback above.
        return false
        #else
        let supportedPlatforms: Set<String> = [
            "nes", "snes", "n64", "gba", "gbc", "gb", "nds",
            // "dc" fehlt bewusst: Dreamcast ist wegen der Audioausgabe deaktiviert,
            // siehe CheckEmulatorSupportUseCase.supportedPlatforms.
            "genesis", "megadrive", "mastersystem", "gamegear", "saturn", "dreamcast",
            "sms", "master-system", "game-gear", "sg1000", "sg-1000", "segacd", "sega-cd", "mega-cd",
            "psx", "ps1", "playstation", "psp",
            "pce", "pc-engine", "pcengine", "turbografx", "tg16", "supergrafx",
            "arcade"
        ]
        return supportedPlatforms.contains { platformSlug.lowercased().contains($0) }
        #endif
    }
}
