import Foundation

/// The focusable entries of the tvOS pause menu. The last two only show while
/// the menu asks whether to quit.
enum TVPauseMenuItem: Hashable {
    case resume, save, load, quit
    case cancelQuit, confirmQuit

    /// The main menu, in on-screen order.
    static let menu: [TVPauseMenuItem] = [.resume, .save, .load, .quit]
    /// The quit confirmation, in on-screen order. Cancel comes first, so the
    /// safe answer is the one that starts focused.
    static let quitConfirmation: [TVPauseMenuItem] = [.cancelQuit, .confirmQuit]
}

/// Pure focus-movement logic for `TVPauseMenuView`, split out so the physical
/// controller path (`EmulatorMenuCommand`, routed through
/// `LibretroSession.onMenuCommand`) can be tested without a live view.
/// The Siri Remote never goes through this: tvOS's own focus engine moves a
/// plain focusable `Button` on its own.
enum TVPauseMenuNavigation {
    /// The item `command` moves focus to from `current`, or `nil` when the
    /// command does not move focus (confirm/back/left/right are the caller's
    /// job: activate the current item, step back, or do nothing). Focus stays
    /// within the group `current` belongs to.
    static func move(from current: TVPauseMenuItem, by command: EmulatorMenuCommand) -> TVPauseMenuItem? {
        let items = TVPauseMenuItem.quitConfirmation.contains(current)
            ? TVPauseMenuItem.quitConfirmation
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
