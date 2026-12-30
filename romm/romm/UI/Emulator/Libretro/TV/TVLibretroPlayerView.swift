import GameController
import os
import SwiftUI
import UIKit

/// Runs one libretro game full-screen with no touch overlay. Everything about
/// the game comes in one `TVPlayback`, so no screen can leave a part of it out.
struct TVLibretroPlayerView: View {
    @State private var viewModel: TVLibretroPlayerViewModel
    @State private var showMenu = false
    @State private var isQuitting = false
    @State private var hasController = Self.anyExtendedGamepadConnected()
    @State private var hotkeyToast: String?
    @State private var hotkeyToastTask: Task<Void, Never>?
    @State private var rewindProgress: LibretroRewindController.RewindProgress?
    @Environment(\.scenePhase) private var scenePhase

    private let romName: String
    private let romCoverURL: URL?
    private let onQuit: () -> Void
    private let getLastSyncUseCase: PGetLastSyncUseCase?
    private let sharesStatesWithIPhone: Bool
    private let controllerProfilePreference: PControllerProfilePreference?
    private let ps1ResolutionPreference: PPS1ResolutionPreference?
    private let picturePreference: PPicturePreference?
    private let analogSticksPreference: PAnalogSticksPreference?
    private let speedHotkeysPreference: PSpeedHotkeysPreference?
    private let selectButtonPreference: PSelectButtonPreference?
    private let controlsHintPreference: PControlsHintPreference?

    init(playback: TVPlayback, getLastSyncUseCase: PGetLastSyncUseCase? = nil, onQuit: @escaping () -> Void) {
        self._viewModel = State(wrappedValue: TVLibretroPlayerViewModel(playback: playback))
        self.romName = playback.romName
        self.romCoverURL = playback.romCoverURL
        self.getLastSyncUseCase = getLastSyncUseCase
        self.onQuit = onQuit
        self.sharesStatesWithIPhone = playback.sharesStatesWithIPhone
        self.controllerProfilePreference = playback.controllerProfilePreference
        self.ps1ResolutionPreference = playback.ps1ResolutionPreference
        self.picturePreference = playback.picturePreference
        self.analogSticksPreference = playback.analogSticksPreference
        self.speedHotkeysPreference = playback.speedHotkeysPreference
        self.selectButtonPreference = playback.selectButtonPreference
        self.controlsHintPreference = playback.controlsHintPreference
    }

    var body: some View {
        TVGameControllerEventScope(content: playerContent)
            .ignoresSafeArea()
            .onAppear {
                // A toggle, so the Menu button still closes the menu should
                // the remote have moved focus back onto the game behind it.
                viewModel.onMenuRequested = { showMenu.toggle() }
                viewModel.onHotkeyFeedback = { showToast($0.message, for: .milliseconds(1500)) }
                viewModel.onNotice = { showToast($0, for: .seconds(6)) }
                viewModel.onRewindProgress = { rewindProgress = $0 }
                viewModel.bootstrap()
                NotificationCenter.default.post(name: .tvLibretroSessionWillStart, object: nil)
            }
            .onDisappear {
                viewModel.teardown()
                hotkeyToastTask?.cancel()
                rewindProgress = nil
                NotificationCenter.default.post(name: .tvLibretroSessionDidEnd, object: nil)
            }
            .task { await viewModel.checkForManual() }
            .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidConnect)) { _ in
                hasController = Self.anyExtendedGamepadConnected()
            }
            .onReceive(NotificationCenter.default.publisher(for: .GCControllerDidDisconnect)) { _ in
                hasController = Self.anyExtendedGamepadConnected()
            }
            .onChange(of: scenePhase) { _, phase in
                switch phase {
                case .background:
                    viewModel.session?.suspendPALFrameRateMatch()
                    pauseForBackground()
                case .active: viewModel.session?.resumePALFrameRateMatchIfNeeded()
                case .inactive: break
                @unknown default: break
                }
            }
            .onChange(of: showMenu) { _, presented in
                // Skip resume when the user is quitting: the session is about to
                // be torn down, kicking the core run-loop back to life would race
                // with that.
                if presented {
                    viewModel.session?.pause()
                    viewModel.session?.beginMenuNavigation()
                } else if !isQuitting {
                    viewModel.session?.endMenuNavigation()
                    // Belt and suspenders alongside the toggle's own reload
                    // (see `TVPauseMenuView.toggleSwapFaceButtons`): resuming
                    // is the one place every settings path funnels through,
                    // so re-applying here too means gameplay never resumes on
                    // a stale mapping no matter how it got out of date.
                    viewModel.session?.reloadControllerPreferences()
                    viewModel.session?.resume()
                }
            }
    }

    /// The pause menu is an overlay here rather than a `fullScreenCover`: a
    /// cover is a separate view controller, outside the `GCEventViewController`,
    /// so tvOS would also read the pad's buttons there and take its right face
    /// button as Back, on top of what the menu does with it.
    private var playerContent: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let session = viewModel.session, !viewModel.isLoading {
                TVLibretroHostView(viewController: session.viewController)
                    .ignoresSafeArea()
            }
            if viewModel.isLoading {
                ProgressView()
                    .foregroundStyle(.white)
            }
            if let error = viewModel.errorMessage {
                VStack(spacing: 12) {
                    Text("Libretro Error").font(.headline).foregroundStyle(.white)
                    Text(error).font(.caption).foregroundStyle(.white.opacity(0.7))
                    Button("Close", action: onQuit)
                }
                .padding()
            }
            if !hasController, !viewModel.isLoading, viewModel.errorMessage == nil {
                Text("Connect a game controller")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .padding(24)
                    .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
            }
            if hotkeyToast != nil || rewindProgress != nil {
                VStack(spacing: 12) {
                    if let hotkeyToast {
                        Text(hotkeyToast)
                            .font(RommTypography.caption)
                            .foregroundStyle(.white)
                            .padding(.vertical, 10)
                            .padding(.horizontal, 20)
                            .background(.black.opacity(0.6), in: Capsule())
                    }
                    if let rewindProgress {
                        RewindIndicatorView(progress: rewindProgress)
                    }
                    Spacer()
                }
                .padding(.top, 48)
                .transition(.opacity)
                .allowsHitTesting(false)
            }
            ControlsHintOverlay(
                isGameVisible: viewModel.hasStarted && !viewModel.isLoading && !showMenu, makeHint: makeControlsHint
            )
            if showMenu {
                TVPauseMenuView(
                    session: viewModel.session,
                    romId: viewModel.romId,
                    romName: romName,
                    romCoverURL: romCoverURL,
                    getLastSyncUseCase: getLastSyncUseCase,
                    sharesStatesWithIPhone: sharesStatesWithIPhone,
                    controllerProfilePreference: controllerProfilePreference,
                    ps1ResolutionPreference: ps1ResolutionPreference,
                    picturePreference: picturePreference,
                    analogSticksPreference: analogSticksPreference,
                    speedHotkeysPreference: speedHotkeysPreference,
                    selectButtonPreference: selectButtonPreference,
                    controlsHintPreference: controlsHintPreference,
                    makeManualReader: viewModel.hasManual ? { viewModel.makeManualReader() } : nil,
                    onResume: { showMenu = false },
                    onDiscChanged: { showToast("Disc \($0) inserted", for: .seconds(3)) },
                    onQuit: {
                        isQuitting = true
                        showMenu = false
                        Task {
                            await Self.waitUntilPadsAreReleased()
                            onQuit()
                        }
                    }
                )
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.25), value: viewModel.isLoading)
        .animation(.easeOut(duration: 0.2), value: showMenu)
        .animation(.easeOut(duration: 0.2), value: hotkeyToast)
        .animation(.easeOut(duration: 0.2), value: rewindProgress)
    }

    private func makeControlsHint() -> ControlsHint? {
        guard controlsHintPreference?.isEnabled ?? true else { return nil }
        guard let session = viewModel.session, let controller = session.playerOneController else { return nil }
        return ControlsHint(
            controller: controller,
            profile: controllerProfilePreference?.profile ?? .automatic,
            chosenSelect: selectButtonPreference?.chosen,
            speedHotkeys: speedHotkeysPreference?.current ?? .selectTriggers,
            canRewind: session.canRewind
        )
    }

    /// tvOS may end the app in the background without another call, so the
    /// in-game save has to be written now. The game then waits in the menu.
    private func pauseForBackground() {
        guard !viewModel.isLoading, viewModel.errorMessage == nil, !isQuitting else { return }
        viewModel.session?.pause()
        showMenu = true
    }

    /// Shows a short text, such as the confirmation for a hotkey, and dismisses it on its
    /// own after a moment, same as a toast. A new one replaces whatever is
    /// still showing instead of queuing behind it.
    private func showToast(_ text: String, for duration: Duration) {
        hotkeyToastTask?.cancel()
        hotkeyToast = text
        hotkeyToastTask = Task {
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            hotkeyToast = nil
        }
    }

    /// The pad button that confirmed Quit is still held here. Closing the
    /// player right away hands its release to the screen below, outside the
    /// `GCEventViewController`, where tvOS acts on it by itself: B goes back,
    /// and on the top level that sends the app to the Home screen.
    private static func waitUntilPadsAreReleased() async {
        let deadline = ContinuousClock.now + .seconds(1)
        while anyPadButtonHeld(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        // Lets UIKit finish the release while the player still holds focus.
        try? await Task.sleep(for: .milliseconds(100))
    }

    private static func anyPadButtonHeld() -> Bool {
        GCController.controllers().contains { controller in
            controller.extendedGamepad?.allButtons.contains { $0.isPressed } == true
        }
    }

    /// The Siri Remote also shows up as a `GCController`, but only with a
    /// micro gamepad profile; it cannot drive gameplay (see
    /// `LibretroSession.attachConnectedControllers`), so it does not count
    /// here either.
    private static func anyExtendedGamepadConnected() -> Bool {
        GCController.controllers().contains { $0.extendedGamepad != nil }
    }
}

private extension ControllerHotkeyFeedback {
    var message: String {
        switch self {
        case .saved: "Saved"
        case .loaded: "Loaded"
        case .fastForwardStarted: "Fast Forward"
        case .rewindUnavailable: "Nothing to rewind yet"
        }
    }
}

/// Shown for as long as the rewind button is held: how far the rewind has gone and
/// how much buffered history is left to keep going. Replaces the one-shot
/// "Rewind" toast, which couldn't show either of those.
private struct RewindIndicatorView: View {
    let progress: LibretroRewindController.RewindProgress

    var body: some View {
        VStack(spacing: 8) {
            Text(Self.secondsLabel(progress.secondsRewound))
                .font(RommTypography.headline)
                .foregroundStyle(.white)
                .monospacedDigit()
            ProgressView(value: progress.bufferRemainingFraction)
                .tint(RommColors.accent)
                .frame(width: 240)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 24)
        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 16))
    }

    /// English-formatted regardless of the device's region, so the decimal
    /// point never turns into a comma.
    private static func secondsLabel(_ seconds: Double) -> String {
        String(format: "-%.1f s", locale: Locale(identifier: "en_US_POSIX"), seconds)
    }
}

#Preview {
    ZStack {
        Color.black.ignoresSafeArea()
        VStack {
            RewindIndicatorView(progress: .init(secondsRewound: 3.2, bufferRemainingFraction: 0.65))
            Spacer()
        }
        .padding(.top, 48)
    }
}

private struct TVLibretroHostView: UIViewControllerRepresentable {
    let viewController: UIViewController
    func makeUIViewController(context: Context) -> UIViewController { viewController }
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}

/// Hosts SwiftUI content inside a `GCEventViewController`. While anything in it
/// has focus, a game controller's buttons only reach the GameController
/// handlers and never UIKit, so tvOS cannot turn them into Back or Select on
/// its own. The Siri Remote is not affected and keeps driving focus.
private struct TVGameControllerEventScope<Content: View>: UIViewControllerRepresentable {
    let content: Content

    func makeUIViewController(context: Context) -> TVGameControllerEventViewController<Content> {
        TVGameControllerEventViewController(rootView: content)
    }

    func updateUIViewController(_ viewController: TVGameControllerEventViewController<Content>, context: Context) {
        viewController.host.rootView = content
    }
}

private final class TVGameControllerEventViewController<Content: View>: GCEventViewController {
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

/// Logs where focus sits once a player cover has closed, under the PadInput
/// category. Back on tvOS only reaches a screen that holds focus, otherwise
/// it falls through to the system and the app goes home.
enum TVPlayerFocusLog {
    static let log = os.Logger(subsystem: Bundle.main.bundleIdentifier ?? "romm", category: "PadInput")

    @MainActor
    static func logFocusAfterDismiss(from screen: String) {
        for delay in [0.3, 2.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                let window = UIApplication.shared.connectedScenes
                    .compactMap { ($0 as? UIWindowScene)?.keyWindow }
                    .first
                let focused = window.flatMap { UIFocusSystem.focusSystem(for: $0)?.focusedItem }
                log.info("""
                    after player on \(screen, privacy: .public), \(delay)s: \
                    focused \(focused.map { String(describing: type(of: $0)) } ?? "nothing", privacy: .public)
                    """)
            }
        }
    }
}
