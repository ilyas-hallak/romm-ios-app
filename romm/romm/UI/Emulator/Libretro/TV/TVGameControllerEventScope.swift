import GameController
import SwiftUI

/// Hosts SwiftUI content inside a `GCEventViewController`. While anything in it
/// has focus, a game controller's buttons only reach the GameController
/// handlers and never UIKit, so tvOS cannot turn them into Back or Select on
/// its own. The Siri Remote is not affected and keeps driving focus.
struct TVGameControllerEventScope<Content: View>: UIViewControllerRepresentable {
    let content: Content

    func makeUIViewController(context: Context) -> TVGameControllerEventViewController<Content> {
        TVGameControllerEventViewController(rootView: content)
    }

    func updateUIViewController(_ viewController: TVGameControllerEventViewController<Content>, context: Context) {
        viewController.host.rootView = content
    }
}

final class TVGameControllerEventViewController<Content: View>: GCEventViewController {
    let host: UIHostingController<Content>

    init(rootView: Content) {
        host = UIHostingController(rootView: rootView)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        controllerUserInteractionEnabled = false
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    /// Gives the controller events back to UIKit while this is still on
    /// screen, the switch Apple describes for going from a game to menus.
    /// Leaving it off until the player is gone can leave the system routing
    /// the next Back past the screen underneath.
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        controllerUserInteractionEnabled = true
    }

    deinit {
        TVPlayerFocusLog.log.info("player container released")
    }

    /// The game and the pause menu answer Menu themselves. One that still gets
    /// here must not travel on and dismiss the player.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard !presses.contains(where: { $0.type == .menu }) else { return }
        super.pressesBegan(presses, with: event)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard !presses.contains(where: { $0.type == .menu }) else { return }
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard !presses.contains(where: { $0.type == .menu }) else { return }
        super.pressesCancelled(presses, with: event)
    }
}

extension GCController {
    /// The pad button that confirmed Quit is still held here. Closing the
    /// player right away hands its release to the screen below, outside the
    /// `GCEventViewController`, where tvOS acts on it by itself: B goes back,
    /// and on the top level that sends the app to the Home screen.
    static func waitUntilPadsAreReleased() async {
        let deadline = ContinuousClock.now + .seconds(1)
        while isAnyPadButtonHeld, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        // Lets UIKit finish the release while the player still holds focus.
        try? await Task.sleep(for: .milliseconds(100))
    }

    private static var isAnyPadButtonHeld: Bool {
        controllers().contains { controller in
            controller.extendedGamepad?.allButtons.contains { $0.isPressed } == true
        }
    }
}
