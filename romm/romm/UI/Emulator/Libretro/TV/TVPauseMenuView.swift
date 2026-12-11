import SwiftUI

/// Pause menu for the tvOS player: resume, save state, load state, quit.
///
/// One save slot, not the 21-slot picker the iOS menu offers: the tvOS MVP
/// only needs a single, obvious "the" save state per game, not a browser.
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
    @State private var statusMessage: String?
    @State private var showQuitConfirmation = false
    @State private var lastSync: SyncMetadata?
    @State private var swapFaceButtons = false

    /// The one slot tvOS saves to. 0-based to match the on-disk layout
    /// (`slot0.state`…) the save-state storage and cloud sync already use.
    private let saveSlot = 0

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
    }

    /// A rounded, glassy card instead of a bare full-screen overlay, so the
    /// menu reads as part of this app rather than a generic tvOS sheet.
    private var menuCard: some View {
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
                menuButton("Save State", item: .save, action: save)
                menuButton("Load State", item: .load, disabled: !hasState, action: load)
                menuButton("Quit", item: .quit, role: .destructive) { showQuitConfirmation = true }
            }
        }
        .padding(48)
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

    private var hasState: Bool { session?.hasState(slot: saveSlot) == true }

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
    /// never disagree about which item is selected.
    private func handle(_ command: EmulatorMenuCommand) {
        if showQuitConfirmation {
            command.answerQuitConfirmation(quit: onQuit, cancel: { showQuitConfirmation = false })
            return
        }
        guard let current = focusedItem else {
            focusedItem = .resume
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
        case .save: save()
        case .load: load()
        case .quit: showQuitConfirmation = true
        }
    }

    private func save() {
        do {
            try session?.saveState(slot: saveSlot)
            statusMessage = "Saved"
        } catch {
            statusMessage = "Error: \(error.localizedDescription)"
        }
    }

    private func load() {
        guard hasState else { return }
        do {
            try session?.loadState(slot: saveSlot)
            onResume()
        } catch {
            statusMessage = "Error: \(error.localizedDescription)"
        }
    }
}
