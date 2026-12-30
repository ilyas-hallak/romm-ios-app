import Foundation

/// An in-game hotkey, run by `ControllerHotkeyEngine` and
/// `LibretroControllerInput`. Lives here only as display data: title, which
/// buttons it takes, and whether they are held or tapped.
enum TVHotkeyAction: CaseIterable {
    case quickSave, quickLoad, fastForward, rewind

    var title: String {
        switch self {
        case .quickSave: "Quick Save"
        case .quickLoad: "Quick Load"
        case .fastForward: "Fast Forward"
        case .rewind: "Rewind"
        }
    }

    /// Whether the button is held down rather than tapped.
    var isHeld: Bool { self == .fastForward || self == .rewind }

    private func buttonLabel(for layout: ControllerLayout) -> String {
        switch self {
        case .quickSave: layout.r1Label
        case .quickLoad: layout.l1Label
        case .fastForward: layout.r2Label
        case .rewind: layout.l2Label
        }
    }

    /// "SELECT+R1" style combo, as the connected controller family prints
    /// its buttons, with held ones marked.
    func comboLabel(for layout: ControllerLayout, speedHotkeys: SpeedHotkeys, selectLabel: String) -> String {
        switch (self, speedHotkeys) {
        case (.rewind, .thumbsticks): return "\(layout.l3Label) (hold)"
        case (.fastForward, .thumbsticks): return "\(layout.r3Label) (hold)"
        default:
            let combo = "\(selectLabel.uppercased())+\(buttonLabel(for: layout))"
            return isHeld ? "\(combo) (hold)" : combo
        }
    }
}

/// The in-game hotkeys shown on the tvOS quick menu's hotkey bar and listed
/// in Controller settings (`TVControllerSettingsView`). One source for both,
/// so the two never drift apart.
enum TVHotkeyReference {
    struct Row: Identifiable {
        let id: String
        let title: String
        let combo: String
    }

    static func rows(for layout: ControllerLayout, speedHotkeys: SpeedHotkeys, selectLabel: String) -> [Row] {
        TVHotkeyAction.allCases.map { action in
            Row(
                id: action.title,
                title: action.title,
                combo: action.comboLabel(for: layout, speedHotkeys: speedHotkeys, selectLabel: selectLabel)
            )
        } + [Row(id: "Pause/Back", title: "Pause/Back", combo: "MENU")]
    }
}
