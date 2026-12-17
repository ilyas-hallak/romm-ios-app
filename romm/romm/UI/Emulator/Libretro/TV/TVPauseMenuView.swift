import GameController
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
///
/// Restart and Quit ask inside the card instead of a system dialog: a dialog
/// is its own view controller, where tvOS would read the pad's buttons as
/// well and answer it with its own layout, ignoring the A/B swap.
struct TVPauseMenuView: View {
    let session: LibretroSession?
    let romId: Int
    let getLastSyncUseCase: PGetLastSyncUseCase?
    /// Whether the iPhone's states for this game load here (same core).
    let sharesStatesWithIPhone: Bool
    let controllerProfilePreference: PControllerProfilePreference?
    let ps1ResolutionPreference: PPS1ResolutionPreference?
    let onResume: () -> Void
    let onQuit: () -> Void

    @FocusState private var focusedItem: TVPauseMenuItem?
    @State private var selectedSlot: Int
    @State private var statusMessage: String?
    @State private var refreshTick = 0
    @State private var pendingConfirmation: TVPauseMenuConfirmation?
    @State private var lastSync: SyncMetadata?
    @State private var controllerProfile = ControllerProfile.automatic
    @State private var swapFaceButtons = false
    @State private var ps1EnhancedResolution = false
    @State private var hasPad = false
    @State private var isFastForwarding = false
    @State private var showPALFrameRateHint = false

    /// Same 21-slot layout the iPhone menu offers. 0-based to match the
    /// on-disk files (`slot0.state`…) the save-state storage and cloud sync
    /// already use.
    private let slots = Array(0...20)

    init(
        session: LibretroSession?,
        romId: Int,
        getLastSyncUseCase: PGetLastSyncUseCase?,
        sharesStatesWithIPhone: Bool,
        controllerProfilePreference: PControllerProfilePreference?,
        ps1ResolutionPreference: PPS1ResolutionPreference?,
        onResume: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.session = session
        self.romId = romId
        self.getLastSyncUseCase = getLastSyncUseCase
        self.sharesStatesWithIPhone = sharesStatesWithIPhone
        self.controllerProfilePreference = controllerProfilePreference
        self.ps1ResolutionPreference = ps1ResolutionPreference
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
            controllerProfile = controllerProfilePreference?.profile ?? .automatic
            swapFaceButtons = controllerProfilePreference?.isSwapped ?? false
            ps1EnhancedResolution = ps1ResolutionPreference?.isEnhanced(forRomId: romId) ?? false
            hasPad = GCController.controllers().contains { $0.extendedGamepad != nil }
            isFastForwarding = session?.isFastForwarding ?? false
            showPALFrameRateHint = session?.shouldShowPALFrameRateHint ?? false
        }
        .onDisappear {
            session?.onMenuCommand = nil
        }
        // The Siri Remote's Menu button. A pad never gets here, its buttons
        // stay out of UIKit while the player is up.
        .onExitCommand { handle(.back) }
        // Runs once the rows of the new state are on screen, so focus has
        // somewhere to land.
        .onChange(of: pendingConfirmation) { previous, pending in
            if pending != nil {
                focusedItem = .cancelConfirmation
            } else {
                focusedItem = previous == .restart ? .reset : .quit
            }
        }
    }

    /// A rounded, glassy card instead of a bare full-screen overlay, so the
    /// menu reads as part of this app rather than a generic tvOS sheet.
    ///
    /// Scrolls rather than growing: nine action rows plus the slot preview no
    /// longer fit a 1080p screen, so the card now has a fixed size and the
    /// focused row is kept on screen by scrolling to its `id` instead.
    private var menuCard: some View {
        Group {
            if let pendingConfirmation {
                confirmationContent(pendingConfirmation)
                    .padding(48)
            } else {
                menuList
            }
        }
        .background(
            RoundedRectangle(cornerRadius: RommRadii.card)
                .fill(Color.black.opacity(0.75))
        )
        .padding(60)
    }

    private var menuList: some View {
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
                    if hasPad {
                        buttonHints
                    }
                    VStack(spacing: 18) {
                        if controllerProfilePreference != nil {
                            controllerProfilePicker
                                .id(TVPauseMenuItem.controllerProfile)
                            swapFaceButtonsRow
                                .id(TVPauseMenuItem.swapFaceButtons)
                        }
                        if offersPS1Resolution {
                            ps1ResolutionRow
                                .id(TVPauseMenuItem.ps1Resolution)
                        }
                        if showPALFrameRateHint {
                            palFrameRateHintRow
                                .id(TVPauseMenuItem.palFrameRateHint)
                        }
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
                            pendingConfirmation = .restart
                        }
                        .id(TVPauseMenuItem.reset)
                        menuButton("Quit", item: .quit, role: .destructive) { pendingConfirmation = .quit }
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
    }

    private func confirmationContent(_ confirmation: TVPauseMenuConfirmation) -> some View {
        VStack(spacing: 28) {
            Text(confirmation == .restart ? "Restart Game?" : "Quit Game?")
                .font(RommTypography.heading)
            Text("Unsaved progress will be lost.")
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
            VStack(spacing: 18) {
                menuButton("Cancel", item: .cancelConfirmation) { pendingConfirmation = nil }
                menuButton(confirmation == .restart ? "Restart" : "Quit", item: .acceptConfirmation, role: .destructive) {
                    accept(confirmation)
                }
            }
        }
    }

    /// The highlight tracks `focusedItem` rather than the style's own focus
    /// state, so the Siri Remote and the controller-driven focus
    /// (`handle(_:)`) always agree on what's highlighted.
    private func menuButton(
        _ title: String,
        item: TVPauseMenuItem,
        role: ButtonRole? = nil,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(title, role: role, action: action)
            .buttonStyle(TVPauseMenuButtonStyle(isHighlighted: focusedItem == item))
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
                .fill(isFocused ? RommColors.accent : Color.white.opacity(0.08))
        )
        .focusable()
        .focused($focusedItem, equals: .slot)
        .onMoveCommand { direction in
            switch direction {
            case .left: adjustSlot(by: -1)
            case .right: adjustSlot(by: 1)
            case .up: moveFocus(from: .slot, by: .up)
            case .down: moveFocus(from: .slot, by: .down)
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

    /// What the face buttons and symbols follow right now.
    private var controllerLayout: ControllerLayout {
        controllerProfile.layout(detected: session?.playerOneControllerLayout)
    }

    /// A left/right stepper like the slot picker, so a pad can change it too.
    /// A change applies at once and is kept for every game.
    private var controllerProfilePicker: some View {
        let value = controllerProfile == .automatic
            ? "Automatic (\(controllerLayout.title))"
            : controllerProfile.title
        return valueRow("Controller", value: value, item: .controllerProfile) { stepControllerProfile(by: $0) }
    }

    /// Swaps on top of the profile, the symbols stay the profile's.
    private var swapFaceButtonsRow: some View {
        valueRow("Swap A/B and X/Y", value: swapFaceButtons ? "On" : "Off", item: .swapFaceButtons) { _ in
            toggleSwapFaceButtons()
        }
    }

    /// PlayStation only. RGB32 output only takes effect on the next
    /// `retro_load_game` (a pcsx_rearmed limitation), so this is remembered per
    /// ROM and applied on the next start rather than live.
    private var offersPS1Resolution: Bool {
        ps1ResolutionPreference != nil && session?.offersPS1ResolutionChoice == true
    }

    private var ps1ResolutionRow: some View {
        valueRow("Resolution", value: ps1EnhancedResolution ? "2x" : "1x", item: .ps1Resolution) { _ in
            togglePS1Resolution()
        }
    }

    /// One-time hint that this game runs at a rate the TV's panel doesn't
    /// natively show (a PAL title at 50 Hz, say), with the system setting
    /// that would fix it off. Disappears for good once confirmed.
    private var palFrameRateHintRow: some View {
        let isFocused = focusedItem == .palFrameRateHint
        return VStack(alignment: .leading, spacing: 6) {
            Text("This game runs at a different rate than your TV. For a smoother picture, turn on Settings \u{2192} Video and Audio \u{2192} Match Content \u{2192} Match Frame Rate.")
                .font(RommTypography.caption)
                .multilineTextAlignment(.leading)
            Text("Don't show this again")
                .font(RommTypography.caption.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 14)
        .padding(.horizontal, 32)
        .background(
            RoundedRectangle(cornerRadius: RommRadii.field)
                .fill(isFocused ? RommColors.accent : Color.white.opacity(0.08))
        )
        .focusable()
        .focused($focusedItem, equals: .palFrameRateHint)
        .onTapGesture { dismissPALFrameRateHint() }
        .onMoveCommand { direction in
            switch direction {
            case .up: moveFocus(from: .palFrameRateHint, by: .up)
            case .down: moveFocus(from: .palFrameRateHint, by: .down)
            case .left, .right: break
            @unknown default: break
            }
        }
    }

    /// A focusable row with a value that left/right, a click or the pad's
    /// confirm changes. `onMoveCommand` takes every direction, so up/down go
    /// through `TVPauseMenuNavigation` here, the same as for the pad.
    private func valueRow(
        _ title: String,
        value: String,
        item: TVPauseMenuItem,
        onStep: @escaping (Int) -> Void
    ) -> some View {
        let isFocused = focusedItem == item
        return HStack(spacing: 20) {
            Text(title)
            Spacer()
            Image(systemName: "chevron.left")
                .opacity(isFocused ? 1 : 0.3)
            Text(value)
                .fontWeight(.semibold)
            Image(systemName: "chevron.right")
                .opacity(isFocused ? 1 : 0.3)
        }
        .font(RommTypography.body)
        .foregroundStyle(.white)
        .padding(.vertical, 16)
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: RommRadii.field)
                .fill(isFocused ? RommColors.accent : Color.white.opacity(0.08))
        )
        .focusable()
        .focused($focusedItem, equals: item)
        .onMoveCommand { direction in
            switch direction {
            case .left: onStep(-1)
            case .right: onStep(1)
            case .up: moveFocus(from: item, by: .up)
            case .down: moveFocus(from: item, by: .down)
            @unknown default: break
            }
        }
        .onTapGesture { onStep(1) }
    }

    private func toggleSwapFaceButtons() {
        swapFaceButtons.toggle()
        controllerProfilePreference?.isSwapped = swapFaceButtons
        session?.reloadControllerPreferences()
    }

    private func togglePS1Resolution() {
        ps1EnhancedResolution.toggle()
        ps1ResolutionPreference?.setEnhanced(ps1EnhancedResolution, forRomId: romId)
        statusMessage = "Applies on next start"
    }

    /// Dismisses the row for good; the preference behind it keeps it from
    /// coming back in a later session.
    private func dismissPALFrameRateHint() {
        session?.dismissPALFrameRateHint()
        showPALFrameRateHint = false
        if focusedItem == .palFrameRateHint { focusedItem = .resume }
    }

    /// Releases whatever face button is held and rebinds the pad, the same
    /// as the iPhone's in-game switch, so nothing is left stuck in the core.
    private func stepControllerProfile(by delta: Int) {
        controllerProfile = controllerProfile.stepped(by: delta)
        controllerProfilePreference?.profile = controllerProfile
        session?.reloadControllerPreferences()
    }

    private var buttonHints: some View {
        HStack(spacing: 36) {
            Label("Select", systemImage: controllerLayout.confirmSymbol)
            Label("Back", systemImage: controllerLayout.backSymbol)
            Text("\(controllerLayout.shoulderButtons)  Resume")
        }
        .font(RommTypography.caption)
        .foregroundStyle(.secondary)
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
        if command == .back {
            if pendingConfirmation != nil {
                pendingConfirmation = nil
            } else {
                onResume()
            }
            return
        }
        guard let current = focusedItem else {
            focusedItem = pendingConfirmation == nil ? .resume : .cancelConfirmation
            return
        }
        if current == .slot, command == .left || command == .right {
            adjustSlot(by: command == .left ? -1 : 1)
            return
        }
        if current == .controllerProfile, command == .left || command == .right {
            stepControllerProfile(by: command == .left ? -1 : 1)
            return
        }
        if current == .swapFaceButtons, command == .left || command == .right {
            toggleSwapFaceButtons()
            return
        }
        if current == .ps1Resolution, command == .left || command == .right {
            togglePS1Resolution()
            return
        }
        if let next = TVPauseMenuNavigation.move(from: current, by: command, isAvailable: isAvailable) {
            focusedItem = next
        } else if command == .confirm {
            activate(current)
        }
    }

    private func moveFocus(from item: TVPauseMenuItem, by command: EmulatorMenuCommand) {
        if let next = TVPauseMenuNavigation.move(from: item, by: command, isAvailable: isAvailable) {
            focusedItem = next
        }
    }

    /// Whether a row is on screen and enabled right now, so focus can land on it.
    private func isAvailable(_ item: TVPauseMenuItem) -> Bool {
        switch item {
        case .controllerProfile, .swapFaceButtons: controllerProfilePreference != nil
        case .ps1Resolution: offersPS1Resolution
        case .palFrameRateHint: showPALFrameRateHint
        case .load: hasState
        case .undoSave: canUndoSave
        case .undoLoad: canUndoLoad
        case .reset: supportsReset
        case .resume, .fastForward, .slot, .save, .quit, .cancelConfirmation, .acceptConfirmation: true
        }
    }

    private func activate(_ item: TVPauseMenuItem) {
        switch item {
        case .controllerProfile: stepControllerProfile(by: 1)
        case .swapFaceButtons: toggleSwapFaceButtons()
        case .ps1Resolution: togglePS1Resolution()
        case .palFrameRateHint: dismissPALFrameRateHint()
        case .resume: onResume()
        case .fastForward: toggleFastForward()
        case .slot: break
        case .save: save()
        case .load: load()
        case .undoSave where canUndoSave: undoSave()
        case .undoSave: break
        case .undoLoad where canUndoLoad: undoLoad()
        case .undoLoad: break
        case .reset where supportsReset: pendingConfirmation = .restart
        case .reset: break
        case .quit: pendingConfirmation = .quit
        case .cancelConfirmation: pendingConfirmation = nil
        case .acceptConfirmation: pendingConfirmation.map(accept)
        }
    }

    private func accept(_ confirmation: TVPauseMenuConfirmation) {
        switch confirmation {
        case .restart: reset()
        case .quit: onQuit()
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

/// A custom style, because `.plain` adds tvOS's own focus platter on top of
/// the accent fill and darkens the label on it.
private struct TVPauseMenuButtonStyle: ButtonStyle {
    let isHighlighted: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(RommTypography.body)
            .foregroundStyle(labelColor(role: configuration.role))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .padding(.horizontal, 32)
            .background(
                RoundedRectangle(cornerRadius: RommRadii.field)
                    .fill(isHighlighted ? RommColors.accent : Color.white.opacity(0.08))
            )
            .scaleEffect(isHighlighted ? 1.03 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: isHighlighted)
    }

    /// Red marks the destructive rows only while they are not highlighted,
    /// red on the accent fill would be hard to read.
    private func labelColor(role: ButtonRole?) -> Color {
        role == .destructive && !isHighlighted ? .red : .white
    }
}
