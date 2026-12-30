import GameController

/// The pad as the stream screen needs it.
@MainActor
protocol PTVStreamPad: AnyObject {
    var onMenuRequested: (() -> Void)? { get set }
    var onMenuCommand: ((EmulatorMenuCommand) -> Void)? { get set }
    /// Nil without a game controller, the Siri Remote does not count.
    var connected: ConnectedPad? { get }
    /// While on, the pad steers the menu and the game sees no button held.
    var isNavigatingMenu: Bool { get set }
    /// Reads the connected pads and the controller settings again.
    func reload()
    func connect(send: @escaping @Sendable (StreamPadMessage) -> Void)
    func disconnect()
    func pressAnalogButton()
    /// Gives the controller back to the system.
    func detach()
    func makeControlsHint() -> ControlsHint?
}

@MainActor
final class TVStreamPad: PTVStreamPad {
    var onMenuRequested: (() -> Void)?
    var onMenuCommand: ((EmulatorMenuCommand) -> Void)?
    private(set) var connected: ConnectedPad?
    var isNavigatingMenu = false {
        didSet { input.setInMenu(isNavigatingMenu) }
    }

    private let input = StreamPadInput()
    private let profilePreference: PControllerProfilePreference
    private let selectButtonPreference: PSelectButtonPreference
    private var reader = StreamPadMenuReader()
    private var controller: GCController?

    init(profilePreference: PControllerProfilePreference, selectButtonPreference: PSelectButtonPreference) {
        self.profilePreference = profilePreference
        self.selectButtonPreference = selectButtonPreference
        // In order, unlike tasks.
        input.onMenuShortcut = { [weak self] in
            DispatchQueue.main.async { self?.onMenuRequested?() }
        }
        input.onMenuState = { [weak self] state, isFirst in
            DispatchQueue.main.async { self?.read(state, isFirst: isFirst) }
        }
    }

    func reload() {
        controller = GCController.controllers().first { $0.extendedGamepad != nil }
        connected = controller.map(ConnectedPad.init)
        let detected = controller.flatMap(ControllerLayout.detect)
        reader.confirmsOnTheRight = profilePreference.confirmsOnTheRight(detected: detected)
        input.use(controller, mapping: StreamPadInput.Mapping(
            selectButton: .resolved(chosen: selectButtonPreference.chosen, hasTouchpad: connected?.hasTouchpad ?? false),
            swapsFaceButtons: profilePreference.swapsFaceButtons(detected: detected)
        ))
    }

    func connect(send: @escaping @Sendable (StreamPadMessage) -> Void) { input.connect(send: send) }
    func disconnect() { input.disconnect() }
    func pressAnalogButton() { input.tap(button: StreamPadState.analogButton) }
    func detach() { input.use(nil, mapping: StreamPadInput.Mapping()) }

    func makeControlsHint() -> ControlsHint? {
        guard let controller else { return nil }
        return ControlsHint(
            controller: controller, profile: profilePreference.profile, chosenSelect: selectButtonPreference.chosen,
            speedHotkeys: nil, canRewind: false
        )
    }

    private func read(_ state: StreamPadState, isFirst: Bool) {
        if isFirst { return reader.begin(with: state) }
        guard isNavigatingMenu else { return }
        for command in reader.commands(for: state) { onMenuCommand?(command) }
    }
}
