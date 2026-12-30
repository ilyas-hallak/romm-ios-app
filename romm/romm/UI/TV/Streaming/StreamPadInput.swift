import Foundation
@preconcurrency import GameController

/// Sends one controller to the stream.
///
/// Works on its own queue, because a busy main thread would delay buttons, and
/// could miss one that was only tapped.
nonisolated final class StreamPadInput: @unchecked Sendable {
    struct Mapping: Sendable {
        var selectButton = SelectButton.standard
        var swapsFaceButtons = false
    }

    /// The server lets go of everything two seconds after the last one.
    private static let heartbeatInterval = DispatchTimeInterval.milliseconds(500)
    private static let tapDuration = DispatchTimeInterval.milliseconds(100)

    /// The menu shortcut was pressed. Called on the pad's queue, like the others.
    var onMenuShortcut: (@Sendable () -> Void)?
    /// What the pad does while a menu is open. The first one is what was held
    /// when it opened.
    var onMenuState: (@Sendable (StreamPadState, _ isFirst: Bool) -> Void)?

    private let queue = DispatchQueue(label: "romm.streaming.pad", qos: .userInteractive)
    private var controller: GCController?
    private var mapping = Mapping()
    private var send: ((StreamPadMessage) -> Void)?
    private var heartbeat: DispatchSourceTimer?
    private var isInMenu = false
    /// Held when the menu closed. The press belonged to the menu, so the game
    /// only sees the next one.
    private var spentButtons: Set<Int> = []
    private var current = StreamPadState.neutral
    private var sent = StreamPadState.neutral

    /// The controller to read from now on, nil for none.
    func use(_ newController: GCController?, mapping: Mapping) {
        queue.async {
            self.mapping = mapping
            if newController !== self.controller {
                self.leave()
                self.release(self.controller)
                self.controller = newController
                self.spentButtons = []
                self.takeOver(newController)
                self.join()
            }
            let pad = newController?.extendedGamepad
            self.apply(pad.map { self.state(of: $0) } ?? .neutral)
        }
    }

    /// While in a menu the game sees no button held.
    func setInMenu(_ isInMenu: Bool) {
        queue.async {
            guard self.isInMenu != isInMenu else { return }
            self.isInMenu = isInMenu
            if isInMenu {
                self.onMenuState?(self.current, true)
            } else {
                self.spentButtons = Set(self.current.buttons.indices.filter { self.current.buttons[$0] > 0 })
            }
            self.sendChanges()
        }
    }

    /// Starts sending. Buttons that are already held are sent right away.
    func connect(send: @escaping @Sendable (StreamPadMessage) -> Void) {
        queue.async {
            self.leave()
            self.send = send
            self.join()
        }
    }

    /// Lets go of every button on the server. Returns once that is on its way.
    func disconnect() {
        queue.sync {
            leave()
            send = nil
        }
    }

    /// The controller moved. Internal so tests can stand in for the hardware.
    func update(_ state: StreamPadState) {
        queue.async { self.apply(state) }
    }

    /// Presses a button the pad itself does not have, even while in a menu.
    func tap(button: Int) {
        queue.async {
            self.send?(.button(button, value: 1))
            self.queue.asyncAfter(deadline: .now() + Self.tapDuration) { self.send?(.button(button, value: 0)) }
        }
    }

    private func apply(_ state: StreamPadState) {
        let wasShortcut = current.isMenuShortcut
        guard state != current else { return }
        current = state
        spentButtons = spentButtons.filter { state.buttons[$0] > 0 }
        sendChanges()
        if state.isMenuShortcut, !wasShortcut { onMenuShortcut?() } else if isInMenu { onMenuState?(state, false) }
    }

    private func sendChanges() {
        guard let send, heartbeat != nil else { return }
        var wanted = isInMenu ? .neutral : current
        for button in spentButtons { wanted.buttons[button] = 0 }
        wanted.messages(since: sent).forEach(send)
        sent = wanted
    }

    private func join() {
        guard let send, let controller else { return }
        send(.connected(name: controller.vendorName ?? "Gamepad"))
        sent = .neutral
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: Self.heartbeatInterval)
        timer.setEventHandler { [weak self] in self?.send?(.heartbeat) }
        timer.resume()
        heartbeat = timer
        sendChanges()
    }

    private func leave() {
        guard let heartbeat else { return }
        heartbeat.cancel()
        self.heartbeat = nil
        send?(.disconnected)
        sent = .neutral
    }

    private func state(of pad: GCExtendedGamepad) -> StreamPadState {
        StreamPadState(pad, selectButton: mapping.selectButton, swapsFaceButtons: mapping.swapsFaceButtons)
    }

    private func takeOver(_ controller: GCController?) {
        guard let controller, let pad = controller.extendedGamepad else { return }
        controller.handlerQueue = queue
        // Otherwise the system waits for its own gestures before passing these on.
        pad.buttonMenu.preferredSystemGestureState = .disabled
        pad.disableRecordingButton()
        pad.valueChangedHandler = { @Sendable [weak self] pad, _ in
            // Already on `queue`, it is the controller's handler queue.
            guard let self else { return }
            self.apply(self.state(of: pad))
        }
    }

    private func release(_ controller: GCController?) {
        guard let controller, let pad = controller.extendedGamepad else { return }
        pad.valueChangedHandler = nil
        pad.buttonMenu.preferredSystemGestureState = .enabled
        pad.enableRecordingButton()
        controller.handlerQueue = .main
    }
}
