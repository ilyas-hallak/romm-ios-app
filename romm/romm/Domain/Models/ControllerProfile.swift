import Foundation

/// The face button layout of a game controller family. Decides which physical
/// button confirms and which symbols the app shows for it.
enum ControllerLayout: Equatable, CaseIterable {
    case xbox, playStation, nintendo

    /// Nintendo pads print A on the right and B at the bottom, the mirror image
    /// of what GameController reports, so their face button pairs get swapped.
    var swapsFaceButtons: Bool { self == .nintendo }

    /// Detects the family from what GameController tells about a pad. `nil`
    /// when nothing gives it away, an unknown pad then uses the Xbox layout.
    static func detect(productCategory: String, vendorName: String?) -> ControllerLayout? {
        let text = "\(productCategory) \(vendorName ?? "")".lowercased()
        if text.contains("dualshock") || text.contains("dualsense") {
            return .playStation
        }
        if text.contains("xbox") {
            return .xbox
        }
        // "Pro Controller" is what a Switch Pro, and pads that pose as one,
        // call themselves.
        let nintendoHints = ["switch", "joy-con", "nintendo", "pro controller"]
        if nintendoHints.contains(where: text.contains) {
            return .nintendo
        }
        return nil
    }
}

/// The controller layout the player picked, or `automatic` to follow the
/// connected pad.
enum ControllerProfile: String, CaseIterable, Identifiable {
    case automatic, xbox, playStation, nintendo

    var id: Self { self }

    /// The layout to play with, given what was detected on the connected pad.
    func layout(detected: ControllerLayout?) -> ControllerLayout {
        switch self {
        case .automatic: detected ?? .xbox
        case .xbox: .xbox
        case .playStation: .playStation
        case .nintendo: .nintendo
        }
    }

    /// The profile for someone who used the old A/B swap switch.
    static func migrated(fromSwappedFaceButtons swapped: Bool) -> ControllerProfile {
        swapped ? .nintendo : .automatic
    }
}

/// The controller profile the player picked, stored globally.
protocol PControllerProfilePreference: PGamepadFaceButtonSwap {
    var profile: ControllerProfile { get set }
    /// Swaps A/B and X/Y on top of what the profile does, for pads whose
    /// labels the profile gets wrong.
    var isSwapped: Bool { get set }
}

extension PControllerProfilePreference {
    /// Gameplay bindings: purely the detected pad plus the manual override.
    /// The chosen profile never changes which physical button drives which
    /// SNES button in a running game, only which one the menu calls confirm.
    func swapsFaceButtons(detected: ControllerLayout?) -> Bool {
        (detected?.swapsFaceButtons ?? false) != isSwapped
    }

    /// Menu confirm: the chosen profile's preferred physical position
    /// (bottom for Xbox/PlayStation, right for Nintendo), independent of
    /// what's actually plugged in, plus the manual override on top.
    func confirmsOnTheRight(detected: ControllerLayout?) -> Bool {
        profile.layout(detected: detected).swapsFaceButtons != isSwapped
    }
}
