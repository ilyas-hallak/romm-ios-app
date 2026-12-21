import Foundation

/// The eight tiles of the quick menu's 4x2 grid, in on-screen position.
enum TVQuickMenuTile: Hashable, CaseIterable {
    case resume, saveState, loadState, undo, fastForward, settings, restart, quit

    /// Row-major layout: row 0 is Resume/Save State/Load State/Undo.
    static let grid: [[TVQuickMenuTile]] = [
        [.resume, .saveState, .loadState, .undo],
        [.fastForward, .settings, .restart, .quit],
    ]

    var title: String {
        switch self {
        case .resume: "Resume"
        case .saveState: "Save State"
        case .loadState: "Load State"
        case .undo: "Undo"
        case .fastForward: "Fast Forward"
        case .settings: "Settings"
        case .restart: "Restart"
        case .quit: "Quit"
        }
    }

    var symbolName: String {
        switch self {
        case .resume: "play.fill"
        case .saveState: "square.and.arrow.down"
        case .loadState: "square.and.arrow.up"
        case .undo: "arrow.uturn.backward"
        case .fastForward: "forward.fill"
        case .settings: "gearshape.fill"
        case .restart: "arrow.clockwise"
        case .quit: "xmark.circle.fill"
        }
    }

    var isDestructive: Bool { self == .restart || self == .quit }
}

/// The slot carousel and the two buttons below it, inside the Save State /
/// Load State overlay.
enum TVStateOverlayItem: Hashable, CaseIterable {
    case slot, confirm, cancel

    static let order: [TVStateOverlayItem] = [.slot, .confirm, .cancel]
}

/// A row inside the Settings overlay.
enum TVSettingsOverlayItem: Hashable, CaseIterable {
    case controllerProfile, swapFaceButtons, ps1Resolution, picture, dualShockAnalog, palFrameRateHint, close

    static let order: [TVSettingsOverlayItem] = [
        .controllerProfile, .swapFaceButtons, .ps1Resolution, .picture, .dualShockAnalog, .palFrameRateHint, .close,
    ]
}

/// Cancel/accept inside the Restart and Quit confirmations.
enum TVConfirmOverlayItem: Hashable, CaseIterable {
    case cancel, accept

    static let order: [TVConfirmOverlayItem] = [.cancel, .accept]
}

/// The overlay the quick menu currently shows on top of its grid, or `nil`
/// for the grid itself.
enum TVQuickMenuOverlay: Equatable {
    case saveState, loadState, settings, confirmRestart, confirmQuit
}

/// Pure focus-movement logic for `TVPauseMenuView`'s grid and its overlays,
/// split out so the physical controller path (routed through
/// `LibretroSession.onMenuCommand`) can be tested without a live view. The
/// Siri Remote never goes through this, tvOS's own focus engine moves a
/// plain focusable `Button` on its own.
enum TVPauseMenuNavigation {
    /// Moves focus across the quick menu's 4x2 grid. A disabled tile is
    /// skipped by continuing in the same direction; at an edge, or once no
    /// further tile is available, focus stays put.
    static func moveGrid(
        from current: TVQuickMenuTile,
        by command: EmulatorMenuCommand,
        isAvailable: (TVQuickMenuTile) -> Bool = { _ in true }
    ) -> TVQuickMenuTile? {
        guard let position = position(of: current) else { return nil }
        let delta: (row: Int, column: Int)
        switch command {
        case .up: delta = (-1, 0)
        case .down: delta = (1, 0)
        case .left: delta = (0, -1)
        case .right: delta = (0, 1)
        case .confirm, .back: return nil
        }
        var next = (row: position.row + delta.row, column: position.column + delta.column)
        while TVQuickMenuTile.grid.indices.contains(next.row),
              TVQuickMenuTile.grid[next.row].indices.contains(next.column) {
            let tile = TVQuickMenuTile.grid[next.row][next.column]
            if isAvailable(tile) { return tile }
            next = (next.row + delta.row, next.column + delta.column)
        }
        return current
    }

    private static func position(of tile: TVQuickMenuTile) -> (row: Int, column: Int)? {
        for (row, tiles) in TVQuickMenuTile.grid.enumerated() {
            if let column = tiles.firstIndex(of: tile) { return (row, column) }
        }
        return nil
    }

    /// Moves focus inside the Save State / Load State overlay: up/down
    /// between the slot carousel and the button row, left/right between
    /// Confirm and Cancel once on that row. A disabled Confirm (an empty slot
    /// while loading) is skipped in favour of Cancel.
    static func moveStateOverlay(
        from current: TVStateOverlayItem,
        by command: EmulatorMenuCommand,
        isConfirmAvailable: Bool
    ) -> TVStateOverlayItem? {
        switch current {
        case .slot:
            guard command == .down else { return nil }
            return isConfirmAvailable ? .confirm : .cancel
        case .confirm:
            switch command {
            case .up: return .slot
            case .right: return .cancel
            default: return nil
            }
        case .cancel:
            switch command {
            case .up: return .slot
            case .left: return isConfirmAvailable ? .confirm : nil
            default: return nil
            }
        }
    }

    /// Moves focus between the Settings overlay's rows, skipping ones that
    /// are hidden right now (no controller preference, not a PS1 core, no
    /// PAL hint to show).
    static func moveSettingsOverlay(
        from current: TVSettingsOverlayItem,
        by command: EmulatorMenuCommand,
        isAvailable: (TVSettingsOverlayItem) -> Bool = { _ in true }
    ) -> TVSettingsOverlayItem? {
        moveLinear(items: TVSettingsOverlayItem.order, from: current, by: command, isAvailable: isAvailable)
    }

    /// Moves focus between Cancel and Accept in the Restart/Quit confirmation.
    static func moveConfirmOverlay(
        from current: TVConfirmOverlayItem,
        by command: EmulatorMenuCommand
    ) -> TVConfirmOverlayItem? {
        moveLinear(items: TVConfirmOverlayItem.order, from: current, by: command, isAvailable: { _ in true })
    }

    private static func moveLinear<Item: Hashable>(
        items: [Item],
        from current: Item,
        by command: EmulatorMenuCommand,
        isAvailable: (Item) -> Bool
    ) -> Item? {
        guard let index = items.firstIndex(of: current) else { return nil }
        let candidates: [Item]
        switch command {
        case .up: candidates = Array(items[..<index].reversed())
        case .down: candidates = Array(items[(index + 1)...])
        case .left, .right, .confirm, .back: return nil
        }
        return candidates.first(where: isAvailable) ?? current
    }
}
