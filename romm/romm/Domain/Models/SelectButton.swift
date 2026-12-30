import Foundation

/// Which button of a pad counts as Select, for games and for the hotkeys.
enum SelectButton: String, CaseIterable, Identifiable, Sendable {
    /// The one left of the middle: Share, Create, View or Minus.
    case standard
    /// A click on the touchpad of a PlayStation pad.
    case touchpad

    var id: String { rawValue }

    /// Pads with a touchpad use it unless the player chose otherwise, because
    /// their Share button also records the screen. No other pad has a choice.
    static func resolved(chosen: SelectButton?, hasTouchpad: Bool) -> SelectButton {
        hasTouchpad ? chosen ?? .touchpad : .standard
    }
}

protocol PSelectButtonPreference: AnyObject {
    /// `nil` until the player picks one.
    var chosen: SelectButton? { get set }
}
