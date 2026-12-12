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
}
