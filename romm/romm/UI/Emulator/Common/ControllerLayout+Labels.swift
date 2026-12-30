import Foundation

extension ControllerProfile {
    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .xbox: "Xbox"
        case .playStation: "PlayStation"
        case .nintendo: "Nintendo"
        }
    }

    /// The profile after this one, wrapping around, for a left/right stepper.
    func stepped(by delta: Int) -> ControllerProfile {
        let all = Self.allCases
        let index = all.firstIndex(of: self)! + delta
        return all[(index % all.count + all.count) % all.count]
    }
}

extension ControllerLayout {
    var title: String {
        switch self {
        case .xbox: "Xbox"
        case .playStation: "PlayStation"
        case .nintendo: "Nintendo"
        }
    }

    /// SF Symbol for the button that confirms in a menu, the pad's `buttonA`.
    var confirmSymbol: String { self == .playStation ? "xmark.circle" : "a.circle" }

    /// SF Symbol for the button that steps back in a menu, the pad's `buttonB`.
    var backSymbol: String { self == .playStation ? "circle.circle" : "b.circle" }

    /// The two shoulder buttons that open and close the pause menu, as the
    /// family prints them.
    var shoulderButtons: String {
        switch self {
        case .xbox: "LB + RB"
        case .playStation: "L1 + R1"
        case .nintendo: "L + R"
        }
    }

    /// The individual shoulder/trigger buttons, as the family prints them,
    /// for the in-game hotkeys (see `TVHotkeyReference`).
    var l1Label: String {
        switch self {
        case .xbox: "LB"
        case .playStation: "L1"
        case .nintendo: "L"
        }
    }

    var r1Label: String {
        switch self {
        case .xbox: "RB"
        case .playStation: "R1"
        case .nintendo: "R"
        }
    }

    var l2Label: String {
        switch self {
        case .xbox: "LT"
        case .playStation: "L2"
        case .nintendo: "ZL"
        }
    }

    var r2Label: String {
        switch self {
        case .xbox: "RT"
        case .playStation: "R2"
        case .nintendo: "ZR"
        }
    }

    /// The stick clicks.
    var l3Label: String {
        switch self {
        case .xbox: "LS"
        case .playStation: "L3"
        case .nintendo: "L Stick"
        }
    }

    var r3Label: String {
        switch self {
        case .xbox: "RS"
        case .playStation: "R3"
        case .nintendo: "R Stick"
        }
    }
}

extension SelectButton {
    var title: String {
        switch self {
        case .standard: "Share / Create"
        case .touchpad: "Touchpad Click"
        }
    }

    /// The button as the hotkey list prints it. Only pads with a touchpad
    /// need to say which of the two it is.
    func hotkeyLabel(hasTouchpad: Bool) -> String {
        guard hasTouchpad else { return "SELECT" }
        return self == .touchpad ? "TOUCHPAD" : "SHARE"
    }
}

extension SpeedHotkeys {
    /// Rewind first, then fast forward, as the pad prints the buttons.
    func title(for layout: ControllerLayout) -> String {
        switch self {
        case .selectTriggers: "Select + \(layout.l2Label) / \(layout.r2Label)"
        case .thumbsticks: "\(layout.l3Label) / \(layout.r3Label)"
        }
    }
}
