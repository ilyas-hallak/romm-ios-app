import Foundation

/// The nine entries of the tvOS pause menu, in on-screen order.
enum TVPauseMenuItem: CaseIterable, Hashable {
    case resume, fastForward, slot, save, load, undoSave, undoLoad, reset, quit
}

/// Pure focus-movement logic for `TVPauseMenuView`, split out so the physical
/// controller path (`EmulatorMenuCommand`, routed through
/// `LibretroSession.onMenuCommand`) can be tested without a live view.
/// The Siri Remote never goes through this: tvOS's own focus engine moves a
/// plain focusable `Button` on its own.
enum TVPauseMenuNavigation {
    /// The item `command` moves focus to from `current`, or `nil` when the
    /// command does not move focus (confirm/back/left/right are the caller's
    /// job: activate the current item, dismiss, adjust the slot, or do
    /// nothing).
    static func move(from current: TVPauseMenuItem, by command: EmulatorMenuCommand) -> TVPauseMenuItem? {
        let items = TVPauseMenuItem.allCases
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
