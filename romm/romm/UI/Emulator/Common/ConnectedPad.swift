import GameController

/// What the app has to know about a connected pad to name its buttons and to
/// offer only what it can do.
struct ConnectedPad: Equatable {
    /// `nil` when nothing gives the family away.
    let layout: ControllerLayout?
    let hasStickClicks: Bool
    let hasTouchpad: Bool

    /// Stands in while no pad is connected. Nearly every pad has stick clicks,
    /// so what needs them stays on offer.
    static let notConnected = ConnectedPad(layout: nil, hasStickClicks: true, hasTouchpad: false)
}

extension ConnectedPad {
    init(_ controller: GCController) {
        let pad = controller.extendedGamepad
        self.init(
            layout: ControllerLayout.detect(controller),
            hasStickClicks: pad?.hasStickClicks ?? false,
            hasTouchpad: pad?.touchpadClick != nil
        )
    }
}

extension GCExtendedGamepad {
    var hasStickClicks: Bool {
        leftThumbstickButton != nil && rightThumbstickButton != nil
    }
}
