import Foundation

/// The focusable entries of the tvOS pause menu. The last two only show while
/// the menu asks to confirm a restart or quit.
enum TVPauseMenuItem: Hashable {
    case controllerProfile, swapFaceButtons, ps1Resolution, palFrameRateHint, resume, fastForward, slot, save, load, undoSave, undoLoad, reset, quit
    case cancelConfirmation, acceptConfirmation

    /// The main menu, in on-screen order.
    static let menu: [TVPauseMenuItem] = [
        .controllerProfile, .swapFaceButtons, .ps1Resolution, .palFrameRateHint, .resume, .fastForward, .slot, .save, .load,
        .undoSave, .undoLoad, .reset, .quit
    ]
    /// The confirmation, in on-screen order. Cancel comes first, so the safe
    /// answer is the one that starts focused.
    static let confirmation: [TVPauseMenuItem] = [.cancelConfirmation, .acceptConfirmation]
}

/// A destructive menu action the card asks about before running it.
enum TVPauseMenuConfirmation: Equatable {
    case restart, quit
}

/// Pure focus-movement logic for `TVPauseMenuView`, split out so the physical
/// controller path (`EmulatorMenuCommand`, routed through
/// `LibretroSession.onMenuCommand`) can be tested without a live view.
/// The Siri Remote never goes through this: tvOS's own focus engine moves a
/// plain focusable `Button` on its own.
enum TVPauseMenuNavigation {
    /// The item `command` moves focus to from `current`, or `nil` when the
    /// command does not move focus (confirm/back/left/right are the caller's
    /// job: activate the current item, step back, adjust a value, or do
    /// nothing). Focus stays within the group `current` belongs to.
    ///
    /// Rows that are hidden or disabled right now are skipped: SwiftUI cannot
    /// focus a disabled button, so landing on one would leave focus where it
    /// was and wall off everything below it. At either end focus stays put.
    static func move(
        from current: TVPauseMenuItem,
        by command: EmulatorMenuCommand,
        isAvailable: (TVPauseMenuItem) -> Bool = { _ in true }
    ) -> TVPauseMenuItem? {
        let items = TVPauseMenuItem.confirmation.contains(current)
            ? TVPauseMenuItem.confirmation
            : TVPauseMenuItem.menu
        guard let index = items.firstIndex(of: current) else { return nil }
        let candidates: [TVPauseMenuItem]
        switch command {
        case .up:
            candidates = items[..<index].reversed()
        case .down:
            candidates = Array(items[(index + 1)...])
        case .left, .right, .confirm, .back:
            return nil
        }
        return candidates.first(where: isAvailable) ?? current
    }
}
