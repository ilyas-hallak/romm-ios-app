import Foundation

/// Whether the two pairs of face buttons are swapped before they reach a core.
///
/// GameController reports Nintendo pads by their printed label, not by
/// position: a Nintendo-style controller (B at the bottom, A on the right)
/// reports `buttonA` for whichever button carries that label, physically on
/// the right, the mirror image of a non-Nintendo pad where `buttonA` sits at
/// the bottom. Flipping A/B and X/Y corrects for that mirroring.
///
/// One switch instead of a free remapper, same reasoning as
/// `EmulatorMenuShortcut`: it covers the layout players actually run into
/// without turning input into a configuration surface.
protocol PGamepadFaceButtonPreference: PGamepadFaceButtonSwap {
    /// `false` leaves each engine on the mapping it has always used.
    var isSwapped: Bool { get set }
}

extension PGamepadFaceButtonPreference {
    /// The switch applies to every pad alike, whatever was detected.
    func swapsFaceButtons(detected: ControllerLayout?) -> Bool { isSwapped }
    /// No profile here, so the same single switch answers both questions.
    func confirmsOnTheRight(detected: ControllerLayout?) -> Bool { isSwapped }
}

/// Whether a pad's face button pairs get swapped before they reach a core.
/// Answered per pad, because a controller profile can follow the pad's family.
protocol PGamepadFaceButtonSwap: AnyObject {
    /// Whether A/B and X/Y should be cross-mapped before reaching the running
    /// core. Purely a fact about the physical pad (detected layout plus the
    /// manual override): gameplay must stay physically correct no matter what
    /// the menu below prefers to call "confirm".
    func swapsFaceButtons(detected: ControllerLayout?) -> Bool

    /// Whether the in-game menu should treat the physically-right face button
    /// as confirm (bottom as back) instead of the other way round. This is a
    /// preference, so it can legitimately disagree with `swapsFaceButtons`
    /// when a profile is forced against a differently-shaped pad.
    func confirmsOnTheRight(detected: ControllerLayout?) -> Bool
}
