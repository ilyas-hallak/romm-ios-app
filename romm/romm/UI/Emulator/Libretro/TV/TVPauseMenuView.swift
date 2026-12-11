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
    /// Whether the iPhone's states for this game load here (same core).
    let sharesStatesWithIPhone: Bool
    let onResume: () -> Void
    let onQuit: () -> Void

    @FocusState private var focusedItem: TVPauseMenuItem?
    @State private var statusMessage: String?
    @State private var showQuitConfirmation = false

    /// The one slot tvOS saves to. 0-based to match the on-disk layout
    /// (`slot0.state`…) the save-state storage and cloud sync already use.
    private let saveSlot = 0

    var body: some View {
        ZStack {
            Color.black.opacity(0.85).ignoresSafeArea()
            VStack(spacing: 28) {
                Text("Paused")
                    .font(.title2.bold())
                if let statusMessage {
                    Text(statusMessage)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if !sharesStatesWithIPhone {
                    Text("Save states from iPhone can't be loaded here, in-game saves sync")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                VStack(spacing: 18) {
                    Button("Resume", action: onResume)
                        .focused($focusedItem, equals: .resume)
                    Button("Save State", action: save)
                        .focused($focusedItem, equals: .save)
                    Button("Load State", action: load)
                        .disabled(!hasState)
                        .focused($focusedItem, equals: .load)
                    Button("Quit", role: .destructive) { showQuitConfirmation = true }
                        .focused($focusedItem, equals: .quit)
                }
            }
            .padding(60)
        }
        .onAppear {
            focusedItem = .resume
            session?.onMenuCommand = { handle($0) }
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

    private var hasState: Bool { session?.hasState(slot: saveSlot) == true }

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
