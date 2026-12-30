import GameController
import SwiftUI

/// Pause menu for the tvOS player: a card with a 4x2 grid of tiles (Resume,
/// Save State, Load State, Undo, Fast Forward, Settings, Restart, Quit), a
/// hotkey bar below it, and the overlays the tiles open (the slot picker for
/// Save/Load State, Settings, the Restart/Quit confirmation and the manual).
///
/// Navigation works two ways at once. The Siri Remote drives `focusedTile`
/// (and the overlays' own `@FocusState`) through tvOS's own focus engine for
/// free, since every item below is a plain focusable `Button`. A physical
/// game controller is already bridged by `LibretroSession` into
/// `EmulatorMenuCommand`s while the menu is open (the same mechanism the
/// iOS pause menu uses), so `handle(_:)` moves the same focus from there too.
///
/// Restart and Quit ask inside the card instead of a system dialog: a dialog
/// is its own view controller, where tvOS would read the pad's buttons as
/// well and answer it with its own layout, ignoring the A/B swap.
struct TVPauseMenuView: View {
    let session: LibretroSession?
    let romId: Int
    let romName: String
    let romCoverURL: URL?
    let getLastSyncUseCase: PGetLastSyncUseCase?
    /// Whether the iPhone's states for this game load here (same core).
    let sharesStatesWithIPhone: Bool
    let controllerProfilePreference: PControllerProfilePreference?
    let ps1ResolutionPreference: PPS1ResolutionPreference?
    let picturePreference: PPicturePreference?
    let analogSticksPreference: PAnalogSticksPreference?
    let speedHotkeysPreference: PSpeedHotkeysPreference?
    let selectButtonPreference: PSelectButtonPreference?
    let controlsHintPreference: PControlsHintPreference?
    /// `nil` when the game has no manual.
    let makeManualReader: (() -> TVManualReaderModel?)?
    let onResume: () -> Void
    let onDiscChanged: (Int) -> Void
    let onQuit: () -> Void

    @FocusState private var focusedTile: TVQuickMenuTile?
    @FocusState private var focusedStateItem: TVStateOverlayItem?
    @FocusState private var focusedSettingsItem: TVSettingsOverlayItem?
    @FocusState private var focusedConfirmItem: TVConfirmOverlayItem?
    @FocusState private var focusedDiscItem: TVDiscOverlayItem?

    @State private var overlay: TVQuickMenuOverlay?
    @State private var selectedSlot: Int
    @State private var statusMessage: String?
    @State private var refreshTick = 0
    @State private var lastSync: SyncMetadata?
    @State private var controllerProfile = ControllerProfile.automatic
    @State private var swapFaceButtons = false
    @State private var ps1EnhancedResolution = false
    @State private var pictureMode = PictureMode.sharp
    @State private var analogSticksEnabled = false
    @State private var speedHotkeys = SpeedHotkeys.selectTriggers
    @State private var chosenSelect: SelectButton?
    @State private var showsControlsHint = true
    @State private var hasPad = false
    /// The tiles alone, `tileGridWidth` spans the whole card.
    @State private var gridWidth: CGFloat?
    @State private var settingsHeight: CGFloat?
    @State private var tileGridWidth: CGFloat?
    @State private var isFastForwarding = false
    @State private var showPALFrameRateHint = false
    @State private var manualReader: TVManualReaderModel?
    @State private var discs: [Int] = []

    /// Same 21-slot layout the iPhone menu offers. 0-based to match the
    /// on-disk files (`slot0.state`...) the save-state storage and cloud
    /// sync already use.
    private let slots = Array(0...20)

    init(
        session: LibretroSession?,
        romId: Int,
        romName: String,
        romCoverURL: URL?,
        getLastSyncUseCase: PGetLastSyncUseCase?,
        sharesStatesWithIPhone: Bool,
        controllerProfilePreference: PControllerProfilePreference?,
        ps1ResolutionPreference: PPS1ResolutionPreference?,
        picturePreference: PPicturePreference? = nil,
        analogSticksPreference: PAnalogSticksPreference? = nil,
        speedHotkeysPreference: PSpeedHotkeysPreference? = nil,
        selectButtonPreference: PSelectButtonPreference? = nil,
        controlsHintPreference: PControlsHintPreference? = nil,
        makeManualReader: (() -> TVManualReaderModel?)? = nil,
        onResume: @escaping () -> Void,
        onDiscChanged: @escaping (Int) -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.session = session
        self.romId = romId
        self.romName = romName
        self.romCoverURL = romCoverURL
        self.getLastSyncUseCase = getLastSyncUseCase
        self.sharesStatesWithIPhone = sharesStatesWithIPhone
        self.controllerProfilePreference = controllerProfilePreference
        self.ps1ResolutionPreference = ps1ResolutionPreference
        self.picturePreference = picturePreference
        self.analogSticksPreference = analogSticksPreference
        self.speedHotkeysPreference = speedHotkeysPreference
        self.selectButtonPreference = selectButtonPreference
        self.controlsHintPreference = controlsHintPreference
        self.makeManualReader = makeManualReader
        self.onResume = onResume
        self.onDiscChanged = onDiscChanged
        self.onQuit = onQuit
        // Pre-select the most recently touched slot, like the iPhone menu does.
        self._selectedSlot = State(initialValue: session?.mostRecentSlot ?? 0)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.85).ignoresSafeArea()
            if overlay == .manual, let manualReader {
                TVManualReaderView(model: manualReader, onClose: closeOverlay)
            } else {
                menuCard
            }
        }
        .onAppear {
            focusedTile = .resume
            session?.onMenuCommand = { handle($0) }
            lastSync = getLastSyncUseCase?.execute(romId: romId)
            controllerProfile = controllerProfilePreference?.profile ?? .automatic
            swapFaceButtons = controllerProfilePreference?.isSwapped ?? false
            ps1EnhancedResolution = ps1ResolutionPreference?.isEnhanced(forRomId: romId) ?? false
            pictureMode = picturePreference?.mode(forRomId: romId) ?? .sharp
            analogSticksEnabled = analogSticksPreference?.isEnabled ?? false
            speedHotkeys = speedHotkeysPreference?.current ?? .selectTriggers
            chosenSelect = selectButtonPreference?.chosen
            showsControlsHint = controlsHintPreference?.isEnabled ?? true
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
        .onChange(of: overlay) { previous, new in
            switch new {
            case .saveState, .loadState: focusedStateItem = .slot
            case .settings: focusedSettingsItem = firstAvailableSettingsItem()
            case .confirmRestart, .confirmQuit: focusedConfirmItem = .cancel
            case .disc: focusedDiscItem = session?.currentDisc.map { .disc($0) } ?? .close
            case .manual: break
            case nil:
                // The grid was gone while the overlay was open, it can't take
                // the focus before it is back.
                Task {
                    try? await Task.sleep(for: .milliseconds(50))
                    focusedTile = tile(opening: previous)
                }
            }
        }
    }

    /// A rounded, glassy card instead of a bare full-screen overlay, so the
    /// menu reads as part of this app rather than a generic tvOS sheet.
    private var menuCard: some View {
        Group {
            switch overlay {
            case .saveState: stateOverlayContent(mode: .save)
            case .loadState: stateOverlayContent(mode: .load)
            case .settings: settingsOverlayContent
            case .confirmRestart: confirmOverlayContent(.restart)
            case .confirmQuit: confirmOverlayContent(.quit)
            case .disc: discOverlayContent
            case .manual, nil: gridContent
            }
        }
        .padding(RommSpacing.cardSpacing)
        .frame(maxWidth: 1350)
        .background(
            RoundedRectangle(cornerRadius: RommRadii.card)
                .fill(Color.black.opacity(0.75))
        )
        .padding(60)
    }

    // MARK: - Grid

    private var gridContent: some View {
        VStack(spacing: RommSpacing.sectionSpacing) {
            header
            tileGrid
                .frame(maxWidth: .infinity)
                .background(
                    GeometryReader { geometry in
                        Color.clear.preference(key: TileGridWidthKey.self, value: geometry.size.width)
                    }
                )
            if hasPad { hotkeyBar }
        }
        .onPreferenceChange(TileGridWidthKey.self) { tileGridWidth = $0 }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 20) {
                TVCoverImage(url: romCoverURL, cornerRadius: RommRadii.thumbnail)
                    .frame(width: 90, height: 120)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Paused")
                        .font(RommTypography.caption)
                        .foregroundStyle(.secondary)
                    Text(romName)
                        .font(RommTypography.heading)
                        .lineLimit(1)
                }
                Spacer()
                TVSaveUploadStatusLabel(romId: romId, lastSync: lastSync, showsNeverSynced: true)
            }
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
        }
    }

    private var tileGrid: some View {
        // The extra row is not part of the grid, which would give all rows the
        // same height.
        VStack(spacing: 20) {
            Grid(horizontalSpacing: 20, verticalSpacing: 20) {
                ForEach(Array(TVQuickMenuTile.grid.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(row, id: \.self) { tile in
                            tileButton(tile)
                        }
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
            if !extraTiles.isEmpty {
                HStack(spacing: 20) {
                    ForEach(extraTiles, id: \.self) { tile in
                        extraTileButton(tile)
                    }
                }
                .frame(width: gridWidth)
            }
        }
    }

    private var extraTiles: [TVQuickMenuTile] {
        var tiles: [TVQuickMenuTile] = []
        if makeManualReader != nil { tiles.append(.manual) }
        if session?.hasSeveralDiscs == true { tiles.append(.disc) }
        return tiles
    }

    private func extraTileButton(_ tile: TVQuickMenuTile) -> some View {
        Button {
            activate(tile)
        } label: {
            Label(tile.title, systemImage: tile.symbolName)
                .font(RommTypography.body)
        }
        .buttonStyle(TVQuickMenuTileStyle(isHighlighted: focusedTile == tile, isDestructive: false, highlightScale: 1.02))
        .focused($focusedTile, equals: tile)
        // The tile style takes all the height it gets, away from the grid above.
        .frame(height: 84)
    }

    private func tileButton(_ tile: TVQuickMenuTile) -> some View {
        let available = isAvailable(tile)
        return Button {
            activate(tile)
        } label: {
            VStack(spacing: 12) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: tile.symbolName)
                        .font(.system(size: 40))
                    if tile == .fastForward, isFastForwarding {
                        Text("ON")
                            .font(RommTypography.caption.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(RommColors.success))
                            .offset(x: 14, y: -10)
                    }
                }
                Text(tile.title)
                    .font(RommTypography.body)
            }
        }
        .buttonStyle(TVQuickMenuTileStyle(isHighlighted: focusedTile == tile, isDestructive: tile.isDestructive))
        .disabled(!available)
        .opacity(available ? 1 : 0.4)
        .focused($focusedTile, equals: tile)
        // Flatter with a third row below, so the card still fits the screen.
        .aspectRatio(extraTiles.isEmpty ? 1 / 0.82 : 1 / 0.6, contentMode: .fit)
    }

    private var hotkeyBar: some View {
        HotkeyBarFlowLayout(spacing: 14, lineSpacing: 14) {
            ForEach(TVHotkeyReference.rows(for: controllerLayout, speedHotkeys: usedSpeedHotkeys, selectLabel: selectLabel)) { row in
                hotkeyChip(row)
            }
        }
        .frame(maxWidth: tileGridWidth ?? .infinity)
    }

    private func hotkeyChip(_ row: TVHotkeyReference.Row) -> some View {
        HStack(spacing: 6) {
            Text(row.combo).fontWeight(.semibold)
            Text("\u{2192}")
            Text(row.title)
        }
        .font(RommTypography.caption)
        .foregroundStyle(.secondary)
        .padding(.vertical, 8)
        .padding(.horizontal, 14)
        .background(Capsule().fill(Color.white.opacity(0.08)))
    }

    /// What the face buttons and symbols follow right now.
    private var controllerLayout: ControllerLayout {
        controllerProfile.layout(detected: pad.layout)
    }

    /// Player one's, the only pad the menu and the hotkeys listen to.
    private var pad: ConnectedPad { session?.playerOnePad ?? .notConnected }

    private var usedSpeedHotkeys: SpeedHotkeys {
        speedHotkeys.supported(hasStickClicks: pad.hasStickClicks)
    }

    private var selectButton: SelectButton {
        .resolved(chosen: chosenSelect, hasTouchpad: pad.hasTouchpad)
    }

    private var selectLabel: String { selectButton.label(hasTouchpad: pad.hasTouchpad) }

    private var hasState: Bool { session?.hasState(slot: selectedSlot) == true }
    private var canUndoSave: Bool { session?.hasUndoSave(slot: selectedSlot) == true }
    private var canUndoLoad: Bool { session?.hasUndoLoad() == true }
    private var supportsReset: Bool { session?.supportsReset == true }

    private func isAvailable(_ tile: TVQuickMenuTile) -> Bool {
        switch tile {
        case .undo: canUndoSave || canUndoLoad
        case .restart: supportsReset
        case .resume, .saveState, .loadState, .fastForward, .settings, .quit, .manual, .disc: true
        }
    }

    private func tile(opening overlay: TVQuickMenuOverlay?) -> TVQuickMenuTile {
        switch overlay {
        case .saveState: .saveState
        case .loadState: .loadState
        case .settings: .settings
        case .confirmRestart: .restart
        case .confirmQuit: .quit
        case .manual: .manual
        case .disc: .disc
        case nil: .resume
        }
    }

    private func activate(_ tile: TVQuickMenuTile) {
        switch tile {
        case .resume: onResume()
        case .saveState: overlay = .saveState
        case .loadState: overlay = .loadState
        case .undo: performUndo()
        case .fastForward: toggleFastForward()
        case .settings: overlay = .settings
        case .restart where supportsReset: overlay = .confirmRestart
        case .restart: break
        case .quit: overlay = .confirmQuit
        case .manual: openManual()
        case .disc: openDiscs()
        }
    }

    private func closeOverlay() {
        overlay = nil
        manualReader = nil
    }

    private func openManual() {
        manualReader = makeManualReader?()
        overlay = manualReader == nil ? nil : .manual
    }

    private func adjustSlot(by delta: Int) {
        selectedSlot = min(max(selectedSlot + delta, slots.first!), slots.last!)
    }

    private func toggleFastForward() {
        isFastForwarding = session?.toggleFastForward() ?? false
    }

    private func performUndo() {
        do {
            if canUndoLoad {
                try session?.undoLoad()
                onResume()
            } else if canUndoSave {
                try session?.undoSave(slot: selectedSlot)
                statusMessage = "Save for slot \(selectedSlot) undone"
                refreshTick += 1
            }
        } catch {
            statusMessage = "Error: \(error.localizedDescription)"
        }
    }

    private func reset() {
        session?.reset()
        onResume()
    }

    // MARK: - Save State / Load State overlay

    private enum StateOverlayMode {
        case save, load

        var title: String { self == .save ? "Save State" : "Load State" }
        var confirmTitle: String { self == .save ? "Save" : "Load" }
    }

    private var isStateOverlayConfirmAvailable: Bool {
        overlay == .loadState ? hasState : true
    }

    private func stateOverlayContent(mode: StateOverlayMode) -> some View {
        VStack(spacing: RommSpacing.sectionSpacing) {
            Text(mode.title)
                .font(RommTypography.heading)
            if let statusMessage {
                Text(statusMessage)
                    .font(RommTypography.body)
                    .foregroundStyle(.secondary)
            }
            slotCarousel
            HStack(spacing: 18) {
                stateOverlayButton(mode.confirmTitle, item: .confirm, disabled: !isStateOverlayConfirmAvailable) {
                    confirmStateOverlay(mode: mode)
                }
                stateOverlayButton("Cancel", item: .cancel) { closeOverlay() }
            }
        }
    }

    private var slotCarousel: some View {
        let isFocused = focusedStateItem == .slot
        return ScrollViewReader { proxy in
            VStack(spacing: 14) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(slots, id: \.self) { slot in
                            slotCard(slot, isCurrent: slot == selectedSlot)
                                .id(slot)
                        }
                    }
                    .padding(.horizontal, 48)
                }
                .onAppear { proxy.scrollTo(selectedSlot, anchor: .center) }
                .onChange(of: selectedSlot) { _, slot in
                    withAnimation { proxy.scrollTo(slot, anchor: .center) }
                }
                Text("Slot \(selectedSlot)")
                    .font(RommTypography.body.weight(.semibold))
            }
            .padding(.vertical, 14)
            .background(
                RoundedRectangle(cornerRadius: RommRadii.field)
                    .fill(isFocused ? RommColors.accent.opacity(0.25) : Color.clear)
            )
            .focusable()
            .focused($focusedStateItem, equals: .slot)
            .onMoveCommand { direction in
                switch direction {
                case .left: adjustSlot(by: -1)
                case .right: adjustSlot(by: 1)
                case .down: focusedStateItem = isStateOverlayConfirmAvailable ? .confirm : .cancel
                case .up: break
                @unknown default: break
                }
            }
            .id(refreshTick)
        }
    }

    private func slotCard(_ slot: Int, isCurrent: Bool) -> some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: RommRadii.thumbnail)
                    .fill(Color.white.opacity(0.05))
                if let image = session?.thumbnail(slot: slot) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: RommRadii.thumbnail))
                } else {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                }
            }
            .aspectRatio(4.0 / 3.0, contentMode: .fit)
            .frame(width: 180)
            HStack(spacing: 6) {
                Text("Slot \(slot)")
                    .font(RommTypography.caption.weight(.semibold))
                if session?.hasState(slot: slot) == true {
                    Circle().fill(RommColors.success).frame(width: 6, height: 6)
                }
            }
            if let date = session?.stateModifiedAt(slot: slot) {
                Text(date.formatted(date: .abbreviated, time: .shortened))
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Empty slot")
                    .font(RommTypography.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: RommRadii.field)
                .fill(isCurrent ? RommColors.accent.opacity(0.25) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: RommRadii.field)
                .stroke(isCurrent ? RommColors.accent : Color.clear, lineWidth: 3)
        )
    }

    private func stateOverlayButton(
        _ title: String,
        item: TVStateOverlayItem,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(title, action: action)
            .buttonStyle(TVPauseMenuButtonStyle(isHighlighted: focusedStateItem == item))
            .disabled(disabled)
            .opacity(disabled ? 0.4 : 1)
            .focused($focusedStateItem, equals: item)
    }

    private func confirmStateOverlay(mode: StateOverlayMode) {
        switch mode {
        case .save: save()
        case .load: load()
        }
    }

    private func save() {
        do {
            try session?.saveState(slot: selectedSlot)
            statusMessage = "Slot \(selectedSlot) saved"
            refreshTick += 1
            closeOverlay()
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

    // MARK: - Settings overlay

    private var settingsOverlayContent: some View {
        VStack(spacing: RommSpacing.cardSpacing) {
            Text("Settings")
                .font(RommTypography.heading)
            // All rows together are taller than the screen. The height keeps the
            // card as small as its rows otherwise.
            ScrollView {
                settingsRows
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { settingsHeight = $0 }
            }
            .frame(maxHeight: settingsHeight)
            settingsCloseButton
        }
    }

    private var settingsRows: some View {
        VStack(spacing: 18) {
            if controllerProfilePreference != nil {
                settingsValueRow(
                    "Controller",
                    value: controllerProfile == .automatic ? "Automatic (\(controllerLayout.title))" : controllerProfile.title,
                    item: .controllerProfile
                ) { stepControllerProfile(by: $0) }
                settingsValueRow("Swap A/B and X/Y", value: swapFaceButtons ? "On" : "Off", item: .swapFaceButtons) { _ in
                    toggleSwapFaceButtons()
                }
            }
            if offersSelectButton {
                settingsValueRow("Select Button", value: touchpadSelectButton.title, item: .selectButton) { _ in
                    toggleSelectButton()
                }
            }
            if offersSpeedHotkeys {
                settingsValueRow("Rewind & Fast Forward", value: speedHotkeys.title(for: controllerLayout), item: .speedHotkeys) { _ in
                    toggleSpeedHotkeys()
                }
            }
            if offersPS1Resolution {
                settingsValueRow("Resolution", value: ps1EnhancedResolution ? "2x" : "1x", item: .ps1Resolution) { _ in
                    togglePS1Resolution()
                }
            }
            if offersPicture {
                settingsValueRow("Picture", value: pictureMode == .sharp ? "Sharp" : "Classic", item: .picture) { _ in
                    togglePictureMode()
                }
            }
            if offersAnalogSticks {
                settingsValueRow("DualShock", value: analogSticksEnabled ? "On" : "Off", item: .dualShockAnalog) { _ in
                    toggleAnalogSticks()
                }
            }
            if controlsHintPreference != nil {
                settingsValueRow("Show Controls at Start", value: showsControlsHint ? "On" : "Off", item: .controlsHint) { _ in
                    toggleControlsHint()
                }
            }
            if showPALFrameRateHint {
                palFrameRateHintRow
            }
        }
    }

    /// Nothing to choose on a pad whose sticks cannot be clicked.
    private var offersSpeedHotkeys: Bool {
        speedHotkeysPreference != nil && pad.hasStickClicks
    }

    /// PlayStation only. RGB32 output only takes effect on the next
    /// `retro_load_game` (a pcsx_rearmed limitation), so this is remembered
    /// per ROM and applied on the next start rather than live.
    private var offersPS1Resolution: Bool {
        ps1ResolutionPreference != nil && session?.offersPS1ResolutionChoice == true
    }

    /// 2D cores only, see `LibretroSession.offersPictureChoice`. Applies live.
    private var offersPicture: Bool {
        session?.offersPictureChoice == true
    }

    /// PlayStation only, same gate as the resolution row above. Lets the
    /// player switch the emulated pad to a DualShock, both sticks active.
    private var offersAnalogSticks: Bool {
        analogSticksPreference != nil && session?.offersAnalogSticks == true
    }

    /// A focusable row with a value that left/right, a click or the pad's
    /// confirm changes. `onMoveCommand` takes every direction, so up/down go
    /// through `TVPauseMenuNavigation` here, the same as for the pad.
    private func settingsValueRow(
        _ title: String,
        value: String,
        item: TVSettingsOverlayItem,
        onStep: @escaping (Int) -> Void
    ) -> some View {
        let isFocused = focusedSettingsItem == item
        return TVMenuValueRow(title: title, value: value, isFocused: isFocused)
        .focusable()
        .focused($focusedSettingsItem, equals: item)
        .onMoveCommand { direction in
            switch direction {
            case .left: onStep(-1)
            case .right: onStep(1)
            case .up: moveSettingsFocus(from: item, by: .up)
            case .down: moveSettingsFocus(from: item, by: .down)
            @unknown default: break
            }
        }
        .onTapGesture { onStep(1) }
    }

    /// One-time hint that this game runs at a rate the TV's panel doesn't
    /// natively show (a PAL title at 50 Hz, say), with the system setting
    /// that would fix it off. Disappears for good once confirmed.
    private var palFrameRateHintRow: some View {
        let isFocused = focusedSettingsItem == .palFrameRateHint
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
        .focused($focusedSettingsItem, equals: .palFrameRateHint)
        .onTapGesture { dismissPALFrameRateHint() }
        .onMoveCommand { direction in
            switch direction {
            case .up: moveSettingsFocus(from: .palFrameRateHint, by: .up)
            case .down: moveSettingsFocus(from: .palFrameRateHint, by: .down)
            case .left, .right: break
            @unknown default: break
            }
        }
    }

    private var settingsCloseButton: some View {
        Button("Close") { closeOverlay() }
            .buttonStyle(TVPauseMenuButtonStyle(isHighlighted: focusedSettingsItem == .close))
            .focused($focusedSettingsItem, equals: .close)
    }

    private func moveSettingsFocus(from item: TVSettingsOverlayItem, by command: EmulatorMenuCommand) {
        if let next = TVPauseMenuNavigation.moveSettingsOverlay(from: item, by: command, isAvailable: isSettingsItemAvailable) {
            focusedSettingsItem = next
        }
    }

    private func isSettingsItemAvailable(_ item: TVSettingsOverlayItem) -> Bool {
        switch item {
        case .controllerProfile, .swapFaceButtons: controllerProfilePreference != nil
        case .selectButton: offersSelectButton
        case .speedHotkeys: offersSpeedHotkeys
        case .ps1Resolution: offersPS1Resolution
        case .picture: offersPicture
        case .dualShockAnalog: offersAnalogSticks
        case .controlsHint: controlsHintPreference != nil
        case .palFrameRateHint: showPALFrameRateHint
        case .close: true
        }
    }

    private func firstAvailableSettingsItem() -> TVSettingsOverlayItem {
        TVSettingsOverlayItem.order.first(where: isSettingsItemAvailable) ?? .close
    }

    private func toggleSwapFaceButtons() {
        swapFaceButtons.toggle()
        controllerProfilePreference?.isSwapped = swapFaceButtons
        session?.reloadControllerPreferences()
    }

    /// Only PlayStation pads have a second button to offer.
    private var offersSelectButton: Bool { selectButtonPreference != nil && ConnectedPad.isTouchpadConnected }

    /// What the pads that have the choice use, player one's may not be one of them.
    private var touchpadSelectButton: SelectButton { .resolved(chosen: chosenSelect, hasTouchpad: true) }

    private func toggleSelectButton() {
        chosenSelect = touchpadSelectButton == .standard ? .touchpad : .standard
        selectButtonPreference?.chosen = chosenSelect
        session?.reloadControllerPreferences()
    }

    private func toggleControlsHint() {
        showsControlsHint.toggle()
        controlsHintPreference?.isEnabled = showsControlsHint
    }

    private func toggleSpeedHotkeys() {
        speedHotkeys = speedHotkeys == .selectTriggers ? .thumbsticks : .selectTriggers
        speedHotkeysPreference?.current = speedHotkeys
        session?.reloadControllerPreferences()
    }

    private func togglePS1Resolution() {
        ps1EnhancedResolution.toggle()
        ps1ResolutionPreference?.setEnhanced(ps1EnhancedResolution, forRomId: romId)
        statusMessage = "Applies on next start"
    }

    private func togglePictureMode() {
        pictureMode = pictureMode == .sharp ? .classic : .sharp
        picturePreference?.setMode(pictureMode, forRomId: romId)
        session?.reloadPictureMode()
    }

    private func toggleAnalogSticks() {
        analogSticksEnabled.toggle()
        analogSticksPreference?.isEnabled = analogSticksEnabled
        session?.reloadAnalogSticks()
    }

    /// Dismisses the row for good; the preference behind it keeps it from
    /// coming back in a later session.
    private func dismissPALFrameRateHint() {
        session?.dismissPALFrameRateHint()
        showPALFrameRateHint = false
        if focusedSettingsItem == .palFrameRateHint { focusedSettingsItem = firstAvailableSettingsItem() }
    }

    /// Releases whatever face button is held and rebinds the pad, the same
    /// as the iPhone's in-game switch, so nothing is left stuck in the core.
    private func stepControllerProfile(by delta: Int) {
        controllerProfile = controllerProfile.stepped(by: delta)
        controllerProfilePreference?.profile = controllerProfile
        session?.reloadControllerPreferences()
    }

    // MARK: - Restart / Quit confirmation

    private enum ConfirmKind {
        case restart, quit

        var title: String { self == .restart ? "Restart Game?" : "Quit Game?" }
        var acceptTitle: String { self == .restart ? "Restart" : "Quit" }
    }

    private func confirmOverlayContent(_ kind: ConfirmKind) -> some View {
        VStack(spacing: 28) {
            Text(kind.title)
                .font(RommTypography.heading)
            Text("Unsaved progress will be lost.")
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
            VStack(spacing: 18) {
                confirmOverlayButton("Cancel", item: .cancel) { closeOverlay() }
                confirmOverlayButton(kind.acceptTitle, item: .accept, role: .destructive) {
                    accept(kind)
                }
            }
        }
    }

    private func confirmOverlayButton(
        _ title: String,
        item: TVConfirmOverlayItem,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(title, role: role, action: action)
            .buttonStyle(TVPauseMenuButtonStyle(isHighlighted: focusedConfirmItem == item))
            .focused($focusedConfirmItem, equals: item)
    }

    private func accept(_ kind: ConfirmKind) {
        switch kind {
        case .restart: reset()
        case .quit: onQuit()
        }
    }

    // MARK: - Disc overlay

    private func openDiscs() {
        discs = session?.availableDiscs ?? []
        statusMessage = nil
        overlay = .disc
    }

    private var discOverlayContent: some View {
        VStack(spacing: 28) {
            Text("Change Disc")
                .font(RommTypography.heading)
            Text(discHint)
                .font(RommTypography.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            VStack(spacing: 18) {
                ForEach(discs, id: \.self) { number in
                    discRow(number)
                }
                discOverlayButton("Close", item: .close) { closeOverlay() }
            }
        }
    }

    private var discHint: String {
        if let statusMessage { return statusMessage }
        return discs.count > 1
            ? "The game continues where it is. Saves stay together."
            : "Download the other discs of this game to change to them here."
    }

    private func discRow(_ number: Int) -> some View {
        let isInserted = session?.currentDisc == number
        return discOverlayButton(isInserted ? "Disc \(number) (inserted)" : "Disc \(number)", item: .disc(number)) {
            changeDisc(to: number)
        }
    }

    private func discOverlayButton(
        _ title: String,
        item: TVDiscOverlayItem,
        action: @escaping () -> Void
    ) -> some View {
        Button(title, action: action)
            .buttonStyle(TVPauseMenuButtonStyle(isHighlighted: focusedDiscItem == item))
            .focused($focusedDiscItem, equals: item)
    }

    private func changeDisc(to number: Int) {
        guard session?.currentDisc != number else {
            closeOverlay()
            return
        }
        do {
            try session?.changeDisc(to: number)
            onResume()
            onDiscChanged(number)
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    // MARK: - Controller/Siri Remote command routing

    /// Moves the same focus a Siri Remote would, so the two input methods
    /// never disagree about which item is selected. Routes to whichever
    /// overlay is open, or the grid when none is.
    private func handle(_ command: EmulatorMenuCommand) {
        switch overlay {
        case nil: handleGrid(command)
        case .saveState, .loadState: handleStateOverlay(command)
        case .settings: handleSettingsOverlay(command)
        case .confirmRestart, .confirmQuit: handleConfirmOverlay(command)
        case .disc: handleDiscOverlay(command)
        case .manual where command == .back: closeOverlay()
        case .manual: manualReader?.handle(command)
        }
    }

    private func handleGrid(_ command: EmulatorMenuCommand) {
        if command == .back {
            onResume()
            return
        }
        guard let current = focusedTile else {
            focusedTile = .resume
            return
        }
        if let next = TVPauseMenuNavigation.moveGrid(
            from: current, by: command, rows: TVQuickMenuTile.rows(extras: extraTiles), isAvailable: isAvailable
        ) {
            focusedTile = next
        } else if command == .confirm {
            activate(current)
        }
    }

    private func handleStateOverlay(_ command: EmulatorMenuCommand) {
        if command == .back {
            closeOverlay()
            return
        }
        guard let current = focusedStateItem else {
            focusedStateItem = .slot
            return
        }
        if current == .slot, command == .left || command == .right {
            adjustSlot(by: command == .left ? -1 : 1)
            return
        }
        if let next = TVPauseMenuNavigation.moveStateOverlay(from: current, by: command, isConfirmAvailable: isStateOverlayConfirmAvailable) {
            focusedStateItem = next
        } else if command == .confirm {
            switch current {
            case .slot: break
            case .confirm where isStateOverlayConfirmAvailable: confirmStateOverlay(mode: overlay == .loadState ? .load : .save)
            case .confirm: break
            case .cancel: closeOverlay()
            }
        }
    }

    private func handleSettingsOverlay(_ command: EmulatorMenuCommand) {
        if command == .back {
            closeOverlay()
            return
        }
        guard let current = focusedSettingsItem else {
            focusedSettingsItem = firstAvailableSettingsItem()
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
        if current == .picture, command == .left || command == .right {
            togglePictureMode()
            return
        }
        if current == .selectButton, command == .left || command == .right {
            toggleSelectButton()
            return
        }
        if current == .controlsHint, command == .left || command == .right {
            toggleControlsHint()
            return
        }
        if current == .speedHotkeys, command == .left || command == .right {
            toggleSpeedHotkeys()
            return
        }
        if current == .dualShockAnalog, command == .left || command == .right {
            toggleAnalogSticks()
            return
        }
        if let next = TVPauseMenuNavigation.moveSettingsOverlay(from: current, by: command, isAvailable: isSettingsItemAvailable) {
            focusedSettingsItem = next
        } else if command == .confirm {
            switch current {
            case .controllerProfile: stepControllerProfile(by: 1)
            case .swapFaceButtons: toggleSwapFaceButtons()
            case .ps1Resolution: togglePS1Resolution()
            case .picture: togglePictureMode()
            case .selectButton: toggleSelectButton()
            case .controlsHint: toggleControlsHint()
            case .speedHotkeys: toggleSpeedHotkeys()
            case .dualShockAnalog: toggleAnalogSticks()
            case .palFrameRateHint: dismissPALFrameRateHint()
            case .close: closeOverlay()
            }
        }
    }

    private func handleDiscOverlay(_ command: EmulatorMenuCommand) {
        if command == .back {
            closeOverlay()
            return
        }
        guard let current = focusedDiscItem else {
            focusedDiscItem = .close
            return
        }
        if let next = TVPauseMenuNavigation.moveDiscOverlay(from: current, by: command, discs: discs) {
            focusedDiscItem = next
        } else if command == .confirm {
            switch current {
            case .disc(let number): changeDisc(to: number)
            case .close: closeOverlay()
            }
        }
    }

    private func handleConfirmOverlay(_ command: EmulatorMenuCommand) {
        if command == .back {
            closeOverlay()
            return
        }
        guard let current = focusedConfirmItem else {
            focusedConfirmItem = .cancel
            return
        }
        if let next = TVPauseMenuNavigation.moveConfirmOverlay(from: current, by: command) {
            focusedConfirmItem = next
        } else if command == .confirm {
            switch current {
            case .cancel: closeOverlay()
            case .accept: accept(overlay == .confirmRestart ? .restart : .quit)
            }
        }
    }
}

/// A setting in an in-game menu, its value sits between two arrows.
struct TVMenuValueRow: View {
    let title: String
    let value: String
    let isFocused: Bool

    var body: some View {
        HStack(spacing: 20) {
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
    }
}

/// A pill-shaped row style for text buttons inside an overlay (Save/Cancel,
/// Close, Restart/Quit confirmation).
struct TVPauseMenuButtonStyle: ButtonStyle {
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

/// Lays out the hotkey bar's chips left to right, wrapping onto a new line
/// between chips once a row runs out of width. Each chip is measured at its
/// own natural size, so a combo like "SELECT+RT (hold)" never gets squeezed
/// narrower than its text and wrapped mid-word, the way `HStack` would. Every
/// line is centered within the available width, so a shorter last line
/// doesn't hang off to one side under a longer one above it.
private struct HotkeyBarFlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    private struct Line {
        var range: Range<Int>
        var width: CGFloat
        var height: CGFloat
    }

    private func lines(for subviews: Subviews, maxWidth: CGFloat) -> [Line] {
        var lines: [Line] = []
        var start = 0
        var width: CGFloat = 0
        var height: CGFloat = 0

        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if width > 0, width + spacing + size.width > maxWidth {
                lines.append(Line(range: start..<index, width: width, height: height))
                start = index
                width = 0
                height = 0
            }
            width += (width > 0 ? spacing : 0) + size.width
            height = max(height, size.height)
        }
        if start < subviews.count {
            lines.append(Line(range: start..<subviews.count, width: width, height: height))
        }
        return lines
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let computedLines = lines(for: subviews, maxWidth: proposal.width ?? .infinity)
        let width = computedLines.map(\.width).max() ?? 0
        let height = computedLines.reduce(0) { $0 + $1.height }
            + CGFloat(max(0, computedLines.count - 1)) * lineSpacing
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY

        for line in lines(for: subviews, maxWidth: bounds.width) {
            var x = bounds.minX + (bounds.width - line.width) / 2
            for index in line.range {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }
}

/// Reports the quick menu's tile grid width, so the hotkey bar below it can
/// cap its own width to the grid's instead of the wider card, keeping both
/// centered on the same axis.
private struct TileGridWidthKey: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        value = nextValue() ?? value
    }
}

/// A larger, glassy tile style for the quick menu's 4x2 grid. A custom
/// style, because `.plain` adds tvOS's own focus platter on top of the
/// accent fill and darkens the label on it.
struct TVQuickMenuTileStyle: ButtonStyle {
    let isHighlighted: Bool
    let isDestructive: Bool
    var highlightScale: CGFloat = 1.06

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(labelColor)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: RommRadii.field)
                    .fill(isHighlighted ? RommColors.accent : Color.white.opacity(0.08))
            )
            .shadow(color: .black.opacity(isHighlighted ? 0.35 : 0), radius: 16, y: 8)
            .scaleEffect(isHighlighted ? highlightScale : 1)
            .offset(y: isHighlighted ? -4 : 0)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.15), value: isHighlighted)
    }

    private var labelColor: Color {
        isDestructive && !isHighlighted ? .red : .white
    }
}
