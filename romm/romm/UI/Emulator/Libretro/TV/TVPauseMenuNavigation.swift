import Foundation

/// The eight tiles of the quick menu's 4x2 grid, in on-screen position, and
/// the entries that only some games have.
enum TVQuickMenuTile: Hashable, CaseIterable {
    case resume, saveState, loadState, undo, fastForward, settings, restart, quit
    case manual, disc

    /// Row-major layout: row 0 is Resume/Save State/Load State/Undo.
    static let grid: [[TVQuickMenuTile]] = [
        [.resume, .saveState, .loadState, .undo],
        [.fastForward, .settings, .restart, .quit],
    ]

    /// `extras` share a flat row of their own below the grid.
    static func rows(extras: [TVQuickMenuTile]) -> [[TVQuickMenuTile]] {
        extras.isEmpty ? grid : grid + [extras]
    }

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
        case .manual: "Manual"
        case .disc: "Change Disc"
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
        case .manual: "book.fill"
        case .disc: "opticaldisc.fill"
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
    case controllerProfile, swapFaceButtons, selectButton, speedHotkeys, ps1Resolution, picture, dualShockAnalog, controlsHint, palFrameRateHint, close

    static let order: [TVSettingsOverlayItem] = [
        .controllerProfile, .swapFaceButtons, .selectButton, .speedHotkeys, .ps1Resolution, .picture, .dualShockAnalog,
        .controlsHint, .palFrameRateHint, .close,
    ]
}

/// Cancel/accept inside the Restart and Quit confirmations.
enum TVConfirmOverlayItem: Hashable, CaseIterable {
    case cancel, accept

    static let order: [TVConfirmOverlayItem] = [.cancel, .accept]
}

/// One row of the disc list, or the button below it.
enum TVDiscOverlayItem: Hashable {
    case disc(Int)
    case close
}

/// The overlay the quick menu currently shows on top of its grid, or `nil`
/// for the grid itself.
enum TVQuickMenuOverlay: Equatable {
    case saveState, loadState, settings, confirmRestart, confirmQuit, manual, disc
}

/// Pure focus-movement logic for `TVPauseMenuView`'s grid and its overlays,
/// split out so the physical controller path (routed through
/// `LibretroSession.onMenuCommand`) can be tested without a live view. The
/// Siri Remote never goes through this, tvOS's own focus engine moves a
/// plain focusable `Button` on its own.
enum TVPauseMenuNavigation {
    /// Moves focus across the quick menu's rows. A disabled tile is skipped by
    /// continuing in the same direction; at an edge, or once no further tile
    /// is available, focus stays put.
    static func moveGrid(
        from current: TVQuickMenuTile,
        by command: EmulatorMenuCommand,
        rows: [[TVQuickMenuTile]] = TVQuickMenuTile.grid,
        isAvailable: (TVQuickMenuTile) -> Bool = { _ in true }
    ) -> TVQuickMenuTile? {
        guard let row = rows.firstIndex(where: { $0.contains(current) }),
              let column = rows[row].firstIndex(of: current) else { return nil }
        let candidates: [TVQuickMenuTile]
        switch command {
        case .up: candidates = rows[..<row].reversed().map { $0[aligned(column, from: rows[row], to: $0)] }
        case .down: candidates = rows[(row + 1)...].map { $0[aligned(column, from: rows[row], to: $0)] }
        case .left: candidates = rows[row][..<column].reversed()
        case .right: candidates = Array(rows[row][(column + 1)...])
        case .confirm, .back: return nil
        }
        return candidates.first(where: isAvailable) ?? current
    }

    /// The tile at the same place on screen in a row with another tile count.
    private static func aligned(_ column: Int, from row: [TVQuickMenuTile], to other: [TVQuickMenuTile]) -> Int {
        column * other.count / row.count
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

    static func moveDiscOverlay(
        from current: TVDiscOverlayItem,
        by command: EmulatorMenuCommand,
        discs: [Int]
    ) -> TVDiscOverlayItem? {
        moveLinear(items: discs.map { .disc($0) } + [.close], from: current, by: command, isAvailable: { _ in true })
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
