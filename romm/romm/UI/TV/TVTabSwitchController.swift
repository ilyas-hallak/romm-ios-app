//
//  TVTabSwitchController.swift
//  romm-tv
//
//  Lets a connected game controller's L1/R1 step through the top tab bar.
//  `LibretroControllerInput` reads the same two buttons for the in-game
//  pause menu, through `valueChangedHandler`; this attaches to
//  `pressedChangedHandler` instead, a separate handler slot the player never
//  touches, and gates on `isGameplayActive` so a press during a game still
//  only reaches the player, not the tab bar underneath it.
//

import GameController

@MainActor
final class TVTabSwitchController {
    var onStep: ((Int) -> Void)?

    private var isGameplayActive = false
    private var connectObserver: NSObjectProtocol?
    private var sessionWillStartObserver: NSObjectProtocol?
    private var sessionDidEndObserver: NSObjectProtocol?

    init() {
        // `queue: .main` already guarantees these fire on the main thread;
        // `assumeIsolated` tells the compiler the same thing so the bodies
        // below can call into this main-actor type directly.
        let center = NotificationCenter.default
        connectObserver = center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] notification in
            MainActor.assumeIsolated {
                guard let self, let controller = notification.object as? GCController else { return }
                self.attach(to: controller)
            }
        }
        sessionWillStartObserver = center.addObserver(forName: .tvLibretroSessionWillStart, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isGameplayActive = true }
        }
        sessionDidEndObserver = center.addObserver(forName: .tvLibretroSessionDidEnd, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.isGameplayActive = false }
        }
        GCController.controllers().forEach(attach)
    }

    deinit {
        let center = NotificationCenter.default
        [connectObserver, sessionWillStartObserver, sessionDidEndObserver].forEach {
            $0.map(center.removeObserver)
        }
    }

    private func attach(to controller: GCController) {
        guard let pad = controller.extendedGamepad else { return }
        pad.leftShoulder.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed, self?.isGameplayActive == false else { return }
            self?.onStep?(-1)
        }
        pad.rightShoulder.pressedChangedHandler = { [weak self] _, _, pressed in
            guard pressed, self?.isGameplayActive == false else { return }
            self?.onStep?(1)
        }
    }
}

extension Notification.Name {
    static let tvLibretroSessionWillStart = Notification.Name("tvLibretroSessionWillStart")
    static let tvLibretroSessionDidEnd = Notification.Name("tvLibretroSessionDidEnd")
}
