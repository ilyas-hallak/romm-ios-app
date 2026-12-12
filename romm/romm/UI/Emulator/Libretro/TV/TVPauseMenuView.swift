import SwiftUI

/// Pause menu for the tvOS player: resume, fast forward, a save-slot picker,
/// load/save and undo on the selected slot, restart, quit.
///
/// Navigation works two ways at once. The Siri Remote drives `focusedItem`
/// through tvOS's own focus engine for free, since every item below is a
/// plain focusable `Button`. A physical game controller is already bridged by
/// `LibretroSession` into `EmulatorMenuCommand`s while the menu is open (the
/// same mechanism the iOS pause menu uses), so `handle(_:)` moves the same
/// `focusedItem` from there too.
struct TVPauseMenuView: View {
    let session: LibretroSession?
    let romId: Int
    let getLastSyncUseCase: PGetLastSyncUseCase?
    /// Whether the iPhone's states for this game load here (same core).
    let sharesStatesWithIPhone: Bool
    let faceButtonPreference: PGamepadFaceButtonPreference?
    let onResume: () -> Void
    let onQuit: () -> Void

    @FocusState private var focusedItem: TVPauseMenuItem?
    @State private var selectedSlot: Int
    @State private var statusMessage: String?
    @State private var refreshTick = 0
    @State private var showQuitConfirmation = false
    @State private var showResetConfirmation = false
    @State private var lastSync: SyncMetadata?
    @State private var swapFaceButtons = false
    @State private var isFastForwarding = false

    /// Same 21-slot layout the iPhone menu offers. 0-based to match the
    /// on-disk files (`slot0.state`…) the save-state storage and cloud sync
    /// already use.
    private let slots = Array(0...20)

    init(
        session: LibretroSession?,
        romId: Int,
        getLastSyncUseCase: PGetLastSyncUseCase?,
        sharesStatesWithIPhone: Bool,
        faceButtonPreference: PGamepadFaceButtonPreference?,
        onResume: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.session = session
        self.romId = romId
        self.getLastSyncUseCase = getLastSyncUseCase
        self.sharesStatesWithIPhone = sharesStatesWithIPhone
        self.faceButtonPreference = faceButtonPreference
        self.onResume = onResume
        self.onQuit = onQuit
        // Pre-select the most recently touched slot, like the iPhone menu does.
        let slots = Array(0...20)
        let mostRecent = slots.compactMap { slot -> (slot: Int, date: Date)? in
            guard let date = session?.stateModifiedAt(slot: slot) else { return nil }
            return (slot, date)
        }.max(by: { $0.date < $1.date })?.slot ?? 0
        self._selectedSlot = State(initialValue: mostRecent)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.85).ignoresSafeArea()
            menuCard
        }
        .onAppear {
            focusedItem = .resume
            session?.onMenuCommand = { handle($0) }
            lastSync = getLastSyncUseCase?.execute(romId: romId)
            swapFaceButtons = faceButtonPreference?.isSwapped ?? false
            isFastForwarding = session?.isFastForwarding ?? false
        }
        .onDisappear {
            session?.onMenuCommand = nil
        }
        .confirmationDialog("Quit Game?", isPresented: $showQuitConfirmation, titleVisibility: .visible) {
            Button("Quit", role: .destructive, action: onQuit)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Unsaved progress will be lost.")
        }
        .confirmationDialog("Restart Game?", isPresented: $showResetConfirmation, titleVisibility: .visible) {
            Button("Restart", role: .destructive, action: reset)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Unsaved progress will be lost.")
        }
    }

    /// A rounded, glassy card instead of a bare full-screen overlay, so the
    /// menu reads as part of this app rather than a generic tvOS sheet.
    ///
    /// Scrolls rather than growing: nine action rows plus the slot preview no
    /// longer fit a 1080p screen, so the card now has a fixed size and the
    /// focused row is kept on screen by scrolling to its `id` instead.
    private var menuCard: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 28) {
                    Text("Paused")
                        .font(RommTypography.heading)
                    if let statusMessage {
                        Text(statusMessage)
                            .font(RommTypography.body)
                            .foregroundStyle(.secondary)
                    }
                    if !sharesStatesWithIPhone {
                        Text("Save states from iPhone can't be loaded here, in-game saves sync")
                            .font(RommTypography.caption)
                            .foregroundStyle(.secondary)
                    }
                    syncStatusLine
                    if faceButtonPreference != nil {
                        faceButtonSwapToggle
                    }
                    VStack(spacing: 18) {
                        menuButton("Resume", item: .resume, action: onResume)
                            .id(TVPauseMenuItem.resume)
                        menuButton(isFastForwarding ? "Fast Forward: On" : "Fast Forward: Off", item: .fastForward, action: toggleFastForward)
                            .id(TVPauseMenuItem.fastForward)
                        slotPicker
                            .id(TVPauseMenuItem.slot)
                        menuButton("Save State", item: .save, action: save)
                            .id(TVPauseMenuItem.save)
                        menuButton("Load State", item: .load, disabled: !hasState, action: load)
                            .id(TVPauseMenuItem.load)
                        menuButton("Undo Save", item: .undoSave, disabled: !canUndoSave, action: undoSave)
                            .id(TVPauseMenuItem.undoSave)
                        menuButton("Undo Load", item: .undoLoad, disabled: !canUndoLoad, action: undoLoad)
                            .id(TVPauseMenuItem.undoLoad)
                        menuButton("Restart Game", item: .reset, role: .destructive, disabled: !supportsReset) {
                            showResetConfirmation = true
                        }
                        .id(TVPauseMenuItem.reset)
                        menuButton("Quit", item: .quit, role: .destructive) { showQuitConfirmation = true }
                            .id(TVPauseMenuItem.quit)
                    }
                }
                .padding(48)
            }
            .onChange(of: focusedItem) { _, item in
                guard let item else { return }
                withAnimation { proxy.scrollTo(item) }
            }
        }
        .background(
            RoundedRectangle(cornerRadius: RommRadii.card)
                .fill(Color.black.opacity(0.75))
        )
        .padding(60)
    }

    /// Background fill tracks `focusedItem` directly instead of a custom
    /// `ButtonStyle`, so the Siri Remote focus ring and the controller-driven
    /// focus (`handle(_:)`) always agree on what's highlighted.
    @ViewBuilder
    private func menuButton(
        _ title: String,
        item: TVPauseMenuItem,
        role: ButtonRole? = nil,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        let isFocused = focusedItem == item
        Button(role: role, action: action) {
            Text(title)
                .font(RommTypography.body)
                .foregroundStyle(role == .destructive ? Color.red : Color.primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .padding(.horizontal, 32)
                .background(
                    RoundedRectangle(cornerRadius: RommRadii.field)
                        .fill(isFocused ? RommColors.accent.opacity(0.9) : Color.white.opacity(0.08))
                )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .focused($focusedItem, equals: item)
    }

    /// Preview, timestamp and a left/right stepper for the slot the Save and
    /// Load buttons below act on. A plain focusable view, not a `Button`: it
    /// needs `onMoveCommand` to turn the Siri Remote's left/right swipe into a
    /// value change instead of a focus move, which also means it has to move
    /// focus up/down itself (see `handle(_:)` for the controller equivalent).
    private var slotPicker: some View {
        let isFocused = focusedItem == .slot
        return VStack(spacing: 14) {
            slotPreview
            HStack(spacing: 20) {
                Image(systemName: "chevron.left")
                    .opacity(isFocused ? 1 : 0.3)
                VStack(spacing: 4) {
                    HStack(spacing: 8) {
                        Text("Slot \(selectedSlot)")
                            .font(RommTypography.body.weight(.semibold))
                        if hasState {
                            Circle().fill(RommColors.success).frame(width: 8, height: 8)
                        }
                    }
                    if let date = session?.stateModifiedAt(slot: selectedSlot) {
                        Text(date.formatted(date: .abbreviated, time: .shortened))
                            .font(RommTypography.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Empty slot")
                            .font(RommTypography.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Image(systemName: "chevron.right")
                    .opacity(isFocused ? 1 : 0.3)
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: RommRadii.field)
                .fill(isFocused ? RommColors.accent.opacity(0.9) : Color.white.opacity(0.08))
        )
        .focusable()
        .focused($focusedItem, equals: .slot)
        .onMoveCommand { direction in
            switch direction {
            case .left: adjustSlot(by: -1)
            case .right: adjustSlot(by: 1)
            case .up: focusedItem = .fastForward
            case .down: focusedItem = .save
            @unknown default: break
            }
        }
        .id(refreshTick)
    }

    @ViewBuilder
    private var slotPreview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: RommRadii.thumbnail)
                .fill(Color.white.opacity(0.05))
            if let image = session?.thumbnail(slot: selectedSlot) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: RommRadii.thumbnail))
            } else {
                Image(systemName: "photo.on.rectangle")
                    .font(.system(size: 32))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(height: 220)
    }

    private var hasState: Bool { session?.hasState(slot: selectedSlot) == true }
    private var canUndoSave: Bool { session?.hasUndoSave(slot: selectedSlot) == true }
    private var canUndoLoad: Bool { session?.hasUndoLoad() == true }
    private var supportsReset: Bool { session?.supportsReset == true }

    private func adjustSlot(by delta: Int) {
        selectedSlot = min(max(selectedSlot + delta, slots.first!), slots.last!)
    }

    /// Toggling swaps the mapping immediately and releases whatever face
    /// button is currently held, the same two things the iPhone's in-game
    /// toggle does, so nothing is left stuck down in the core.
    private var faceButtonSwapToggle: some View {
        Toggle("Swap A/B and X/Y", isOn: $swapFaceButtons)
            .font(RommTypography.body)
            .tint(RommColors.accent)
            .padding(.horizontal, 32)
            .onChange(of: swapFaceButtons) { _, newValue in
                faceButtonPreference?.isSwapped = newValue
                session?.reloadControllerPreferences()
            }
    }

    @ViewBuilder
    private var syncStatusLine: some View {
        if let lastSync {
            Label("Saved to server", systemImage: "checkmark.circle.fill")
                .font(RommTypography.caption)
                .foregroundStyle(RommColors.success)
                .help(lastSync.date.formatted(.relative(presentation: .named)))
        } else {
            Label("Not synced yet", systemImage: "icloud.slash")
                .font(RommTypography.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Moves the same focus a Siri Remote would, so the two input methods
    /// never disagree about which item is selected. The slot's left/right is
    /// handled here directly, mirroring `onMoveCommand` above, since
    /// `TVPauseMenuNavigation` only ever moves focus up/down.
    private func handle(_ command: EmulatorMenuCommand) {
        if showQuitConfirmation {
            command.answerQuitConfirmation(quit: onQuit, cancel: { showQuitConfirmation = false })
            return
        }
        if showResetConfirmation {
            command.answerQuitConfirmation(quit: reset, cancel: { showResetConfirmation = false })
            return
        }
        guard let current = focusedItem else {
            focusedItem = .resume
            return
        }
        if current == .slot, command == .left || command == .right {
            adjustSlot(by: command == .left ? -1 : 1)
            return
        }
        if let next = TVPauseMenuNavigation.move(from: current, by: command) {
            focusedItem = next
            return
        }
        switch command {
        case .confirm: activate(current)
        case .back: onResume()
        case .up, .down, .left, .right: break
        }
    }

    private func activate(_ item: TVPauseMenuItem) {
        switch item {
        case .resume: onResume()
        case .fastForward: toggleFastForward()
        case .slot: break
        case .save: save()
        case .load: load()
        case .undoSave where canUndoSave: undoSave()
        case .undoSave: break
        case .undoLoad where canUndoLoad: undoLoad()
        case .undoLoad: break
        case .reset where supportsReset: showResetConfirmation = true
        case .reset: break
        case .quit: showQuitConfirmation = true
        }
    }

    private func save() {
        do {
            try session?.saveState(slot: selectedSlot)
            statusMessage = "Slot \(selectedSlot) saved"
            refreshTick += 1
        } catch {
            statusMessage = "Error: \(error.localizedDescription)"
        }
    }

    private func load() {
        guard hasState else { return }
        do {
            try session?.loadState(slot: selectedSlot)
            onResume()
        } catch {
            statusMessage = "Error: \(error.localizedDescription)"
        }
    }

    private func reset() {
        session?.reset()
        onResume()
    }

    private func toggleFastForward() {
        isFastForwarding = session?.toggleFastForward() ?? false
    }

    private func undoSave() {
        do {
            try session?.undoSave(slot: selectedSlot)
            statusMessage = "Save for slot \(selectedSlot) undone"
            refreshTick += 1
        } catch {
            statusMessage = "Error: \(error.localizedDescription)"
        }
    }

    private func undoLoad() {
        do {
            try session?.undoLoad()
            onResume()
        } catch {
            statusMessage = "Error: \(error.localizedDescription)"
        }
    }
}
