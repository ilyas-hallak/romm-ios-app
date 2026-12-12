import Foundation

/// The focusable entries of the tvOS pause menu. The last two only show while
/// the menu asks to confirm a restart or quit.
enum TVPauseMenuItem: Hashable {
    case controllerProfile, resume, fastForward, slot, save, load, undoSave, undoLoad, reset, quit
    case cancelConfirmation, acceptConfirmation

    /// The main menu, in on-screen order.
    static let menu: [TVPauseMenuItem] = [
        .controllerProfile, .resume, .fastForward, .slot, .save, .load, .undoSave, .undoLoad, .reset, .quit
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
    /// job: activate the current item, step back, adjust the slot, or do
    /// nothing). Focus stays within the group `current` belongs to.
    static func move(from current: TVPauseMenuItem, by command: EmulatorMenuCommand) -> TVPauseMenuItem? {
        let items = TVPauseMenuItem.confirmation.contains(current)
            ? TVPauseMenuItem.confirmation
            : TVPauseMenuItem.menu
        guard let index = items.firstIndex(of: current) else { return nil }
        switch command {
        case .up:
            return items[max(items.startIndex, index - 1)]
        case .down:
            return items[min(items.index(before: items.endIndex), index + 1)]
        case .left, .right, .confirm, .back:
            return nil
        }
    }
}
