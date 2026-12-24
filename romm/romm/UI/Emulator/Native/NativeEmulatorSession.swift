#if !APP_STORE
import Foundation
import UIKit
import AVFoundation
import os
import DeltaCore
import GBADeltaCore
import GameController

enum NativeEmulatorPlaybackRate {
    static let normal = 1.0
    static let fastForward = 2.0

    static func value(isFastForwarding: Bool) -> Double {
        isFastForwarding ? fastForward : normal
    }
}

/// GameViewController subclass that forces the on-screen controller skin to
/// reload after a rotation. DeltaCore only loads the skin image on initial
/// layout, so without this the portrait skin stays active in landscape and the
/// controller renders as a centered portrait-aspect block.
final class RommGameViewController: GameViewController {
    private var didApplyInitialSkin = false

    /// Screen placement preference (drag-to-move + height). Set before `loadViewIfNeeded()`.
    var screenPositionPreference: PEmulatorScreenPositionPreference?

    /// Custom controller skin picked in Settings, or `nil` for the core's
    /// built-in one. Whether a skin can render depends on the current traits,
    /// which only exist once the view has a window and change on every
    /// rotation, so the decision is re-made on every skin pass rather than
    /// once at setup.
    var customControllerSkin: ControllerSkin?

    /// `verticalOffset` captured at the start of a drag, so the whole gesture is
    /// applied relative to it.
    private var basePanOffset: Double?

    /// Lets the user drag the game vertically. Only enabled while the on-screen
    /// controls are hidden (a physical controller is connected), so it never
    /// competes with the touch skin. Toggled from the session.
    private lazy var screenPanRecognizer: UIPanGestureRecognizer = {
        let r = UIPanGestureRecognizer(target: self, action: #selector(handleScreenPan(_:)))
        r.isEnabled = false
        return r
    }()

    /// Enable/disable drag-to-move from the session (mirrors control visibility).
    var isScreenDragEnabled: Bool {
        get { screenPanRecognizer.isEnabled }
        set { screenPanRecognizer.isEnabled = newValue }
    }

    /// Whether the phone's own game picture should be invisible right now (Phone
    /// as Controller: the TV already shows the game, so the phone only needs its
    /// touch controls). The core keeps rendering into these views regardless,
    /// only their on-screen presentation is suppressed.
    var isPhoneVideoHidden = false {
        didSet { applyPhoneVideoHiddenState() }
    }

    /// Re-applies `isPhoneVideoHidden` to the current `gameViews`. DeltaCore's
    /// `updateGameViews()` rebuilds that array on every skin or trait change and
    /// always starts a rebuilt view unhidden, so this has to run again after
    /// every rebuild, not just when the flag itself changes.
    ///
    /// A touch screen stays visible throughout: on the DS the lower screen is
    /// what the player taps on, hiding it would mean tapping blind.
    func applyPhoneVideoHiddenState() {
        for (gameView, isTouchScreen) in zip(gameViews, touchScreenFlags) {
            gameView.isHidden = isPhoneVideoHidden && !isTouchScreen
        }
    }

    /// One flag per entry in `gameViews`, in the same order: DeltaCore builds
    /// the views from the skin's screens in exactly that order.
    private var touchScreenFlags: [Bool] {
        ExternalDisplayPolicy.touchScreenFlags(
            from: skinScreens,
            gameViewCount: gameViews.count
        )
    }

    /// Asks the skin about its screens. The traits arrive with the first layout
    /// pass, and a skin may well name no screen at all for the ones it gets.
    private var skinScreens: ExternalDisplayPolicy.SkinScreens {
        // No items means the skin has no layout for these traits at all, which
        // tells us nothing, so it must not release the picture.
        guard let traits = controllerView?.controllerSkinTraits,
              let skin = controllerView?.controllerSkin,
              let items = skin.items(for: traits)
        else { return .unknown }

        guard let screens = skin.screens(for: traits), !screens.isEmpty else {
            // Nothing named, so ask what the skin puts on the picture instead.
            // A touch item means the picture carries a touch screen, even though
            // no screen says so.
            return .noneNamed(touches: items.contains { $0.kind == .touchScreen })
        }
        return .screens(screens.map(\.isTouchScreen))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.addGestureRecognizer(screenPanRecognizer)
    }

    override func viewWillTransition(
        to size: CGSize,
        with coordinator: UIViewControllerTransitionCoordinator
    ) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.reapplyControllerSkin()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // DeltaCore has just positioned `gameViews`; nudge them to the user's
        // custom placement before the frame is committed.
        applyCustomScreenPlacement()
        guard !didApplyInitialSkin,
              view.window != nil,
              view.bounds.width > 0, view.bounds.height > 0 else { return }
        didApplyInitialSkin = true
        reapplyControllerSkin()
    }

    /// Whether the custom placement applies right now: only while a physical
    /// controller is connected (so a gamepad case doesn't cover the game),
    /// portrait, single-screen (dual-screen systems like DS keep the default).
    private var isCustomPlacementActive: Bool {
        guard view.bounds.height >= view.bounds.width else { return false }
        guard gameViews.count == 1 else { return false }
        return EmulatorControllerState.isConnected
    }

    /// Repositions the single game screen: limits its height to `heightFraction`
    /// of the safe area and slides it to `verticalOffset` (0 = top … 1 = bottom).
    private func applyCustomScreenPlacement() {
        guard let pref = screenPositionPreference else { return }
        guard isCustomPlacementActive, let gameView = gameViews.first else { return }

        let current = gameView.frame
        guard current.width > 0, current.height > 0 else { return }

        let insets = view.safeAreaInsets
        let availableTop = insets.top
        let availableHeight = view.bounds.height - insets.top - insets.bottom
        guard availableHeight > 0 else { return }

        let fraction = CGFloat(min(1.0, max(0.3, pref.heightFraction)))
        let offset = CGFloat(min(1.0, max(0.0, pref.verticalOffset)))

        // Fit the game (keeping its aspect ratio) into a box that is at most
        // `fraction` of the available height and the full width.
        let box = CGRect(x: 0, y: 0, width: view.bounds.width, height: availableHeight * fraction)
        let fitted = AVMakeRect(aspectRatio: current.size, insideRect: box)

        let x = ((view.bounds.width - fitted.width) / 2).rounded()
        let free = max(0, availableHeight - fitted.height)
        let y = (availableTop + offset * free).rounded()
        gameView.frame = CGRect(x: x, y: y, width: fitted.width.rounded(), height: fitted.height.rounded())
    }

    /// Drag-to-move handler: converts the vertical pan into a `verticalOffset`
    /// (0…1) relative to where the drag started, then re-lays out so
    /// `applyCustomScreenPlacement()` slides the game live.
    @objc private func handleScreenPan(_ gesture: UIPanGestureRecognizer) {
        guard let pref = screenPositionPreference, isCustomPlacementActive,
              let gameView = gameViews.first else { return }

        switch gesture.state {
        case .began:
            basePanOffset = pref.verticalOffset
        case .changed:
            let availableHeight = view.bounds.height - view.safeAreaInsets.top - view.safeAreaInsets.bottom
            // Free travel = space not taken by the game; the height is fixed
            // during a vertical drag, so this stays stable across the gesture.
            let free = max(1, availableHeight - gameView.frame.height)
            let base = basePanOffset ?? pref.verticalOffset
            let delta = Double(gesture.translation(in: view).y / free)
            pref.verticalOffset = min(1.0, max(0.0, base + delta))
            view.setNeedsLayout()
        case .ended, .cancelled, .failed:
            basePanOffset = nil
        default:
            break
        }
    }

    /// Reassign the controller skin to rebuild `gameViews` for dual-screen
    /// systems (e.g. Nintendo DS). Setting `controllerSkin` posts the change
    /// notification that triggers `GameViewController.updateGameViews()`,
    /// which `updateControllerSkin()` alone does not do.
    ///
    /// This is also where a custom skin wins or loses: it is only kept while it
    /// can actually render for the current traits, otherwise we swap back to the
    /// core's built-in skin. A skin that only ships portrait artwork must not
    /// leave the player with an invisible overlay after rotating.
    private func reapplyControllerSkin() {
        guard let cv = controllerView else { return }
        guard let skin = resolvedControllerSkin(for: cv) else { return }
        cv.controllerSkin = skin
    }

    private func resolvedControllerSkin(for cv: ControllerView) -> ControllerSkinProtocol? {
        if let custom = customControllerSkin, canRender(custom, in: cv) { return custom }
        guard let gameType = game?.type,
              let standard = ControllerSkin.standardControllerSkin(for: gameType) else {
            // No standard skin to fall back to: keep whatever is loaded rather
            // than clearing the controls entirely.
            return cv.controllerSkin
        }
        return standard
    }

    /// A skin without artwork for the current traits renders as an invisible
    /// overlay, which would look like the controls simply vanished.
    private func canRender(_ skin: ControllerSkin, in cv: ControllerView) -> Bool {
        guard let traits = cv.controllerSkinTraits,
              let supported = skin.supportedTraits(for: traits) else { return false }
        return skin.image(for: supported, preferredSize: cv.controllerSkinSize ?? .medium) != nil
    }
}

@MainActor
final class NativeEmulatorSession: NSObject, GameViewControllerDelegate {

    private let gameURL: URL
    private let gameType: GameType
    private let saveStates: PEmulatorSaveStatesUseCase
    private let romId: Int
    private let cloudSync: CloudSaveSyncService?
    private let logger = Logger.ui
    let screenPositionPreference: PEmulatorScreenPositionPreference
    private let faceButtonPreference: PGamepadFaceButtonPreference?

    /// Watches the pad for the configured menu shortcut and steers the open menu.
    /// Held strongly because DeltaCore keeps its receivers weakly.
    private let menuInput: NativeMenuInput

    var onMenuRequested: (() -> Void)?
    /// Controller steps for the open in-game menu, see `beginMenuNavigation()`.
    var onMenuCommand: ((EmulatorMenuCommand) -> Void)?
    /// While the menu is open the controllers drive it instead of the game.
    private var isMenuNavigating = false
    /// Reports whether the on-screen touch controls are currently hidden, so the
    /// SwiftUI layer can show a standalone menu button in their place.
    var onControlsHiddenChanged: ((Bool) -> Void)?
    /// Called with a user-facing message when the resume slot can't be loaded.
    var onResumeFailed: ((String) -> Void)?
    /// Called once the core runs, so after the battery save arrived.
    var onStarted: (() -> Void)?

    private(set) var isFastForwarding = false

    private lazy var teardown = EmulatorCoreTeardown { [logger] timeout in
        logger.error("Core still stopping after \(timeout) s, left running in the background")
    }

    /// Tokens of the audio session observers, kept so `stop()` can remove them:
    /// block-based observers are not covered by `removeObserver(self)`.
    private var audioObservers: [any NSObjectProtocol] = []

    let viewController: GameViewController

    private enum Phase { case launching, running, stopped }
    /// The pull before launch can take a while. Until `start()` has set the
    /// core up, `resume()` must not start it: DeltaCore would run a `.stopped`
    /// core without controllers or the battery save (issue #178).
    private var phase = Phase.launching
    var isLaunching: Bool { phase == .launching }

    /// The view is in the background or shows the menu.
    private var isSuspended = false

    /// DeltaCore starts and resumes the core by itself, as its view appears and
    /// whenever the app turns active. Closed until the battery save is in place,
    /// and again for as long as the session is suspended.
    private let mayRun = OSAllocatedUnfairLock(initialState: false)

    /// Owned here so the display manager can hold it weakly: the target must not
    /// outlive the core it renders from.
    private var externalRenderTarget: DeltaCoreExternalRenderTarget?

    /// The phone on the network that plays as the second player, while one is
    /// connected. Held strongly because DeltaCore keeps its controllers weakly.
    private var remoteController: RemoteGameController?

    // MARK: - GameViewControllerDelegate

    /// Asked on the main thread as well as on DeltaCore's own queue.
    nonisolated func gameViewControllerShouldResumeEmulation(_ gameViewController: GameViewController) -> Bool {
        mayRun.withLock { $0 }
    }

    func gameViewController(_ gameViewController: GameViewController, handleMenuInputFrom gameController: GameController) {
        onMenuRequested?()
    }

    /// DeltaCore calls this after every gameViews rebuild, so re-apply the hidden state.
    func gameViewController(_ gameViewController: GameViewController, didUpdateGameViews gameViews: [GameView]) {
        (viewController as? RommGameViewController)?.applyPhoneVideoHiddenState()
    }

    private var emulatorCore: EmulatorCore? {
        viewController.emulatorCore
    }

    init(gameURL: URL, gameType: GameType, romId: Int, saveStates: PEmulatorSaveStatesUseCase, screenPositionPreference: PEmulatorScreenPositionPreference, controllerSkinURL: URL? = nil, faceButtonPreference: PGamepadFaceButtonPreference? = nil, menuShortcutPreference: PEmulatorMenuShortcutPreference? = nil, cloudSync: CloudSaveSyncService? = nil) {
        self.gameURL = gameURL
        self.gameType = gameType
        self.romId = romId
        self.saveStates = saveStates
        self.cloudSync = cloudSync
        self.screenPositionPreference = screenPositionPreference
        self.faceButtonPreference = faceButtonPreference
        self.menuInput = NativeMenuInput(
            menuShortcutPreference: menuShortcutPreference,
            faceButtonPreference: faceButtonPreference
        )

        let vc = RommGameViewController()
        vc.screenPositionPreference = screenPositionPreference
        vc.loadViewIfNeeded()
        // Setting `game` makes DeltaCore run `prepareForGame()`, which installs
        // the core's built-in skin. A custom skin is handed to the view
        // controller instead of assigned here, so it survives that call and gets
        // re-validated against the current traits on every layout and rotation.
        vc.game = Game(fileURL: gameURL, type: gameType)
        vc.controllerView?.playerIndex = 0
        vc.customControllerSkin = Self.loadControllerSkin(at: controllerSkinURL, gameType: gameType)
        self.viewController = vc
        super.init()
        vc.delegate = self
        // Routed through the same entry point as DeltaCore's own `.menu` input
        // below, so the menu opens the same way whichever path got there.
        menuInput.onMenuRequested = { [weak self] in
            self?.onMenuRequested?()
        }
        menuInput.onMenuCommand = { [weak self] command in
            self?.onMenuCommand?(command)
        }
    }

    /// Loads the `.deltaskin` at `url`, or returns `nil` to stay on the built-in
    /// skin. A skin the user imported for another system must never be applied,
    /// since its button layout wouldn't match the running core.
    private static func loadControllerSkin(at url: URL?, gameType: GameType) -> ControllerSkin? {
        guard let url else { return nil }
        guard let skin = ControllerSkin(fileURL: url) else {
            Logger.ui.warning("Controller skin \(url.lastPathComponent) failed to load, using the built-in skin")
            return nil
        }
        guard skin.gameType == gameType else {
            Logger.ui.warning("Controller skin \(url.lastPathComponent) is for \(skin.gameType.rawValue), not \(gameType.rawValue)")
            return nil
        }
        return skin
    }

    // MARK: - Slot info

    func hasState(slot: Int) -> Bool {
        (try? saveStates.readState(romId: romId, slot: slot)) != nil
    }

    func stateModifiedAt(slot: Int) -> Date? {
        saveStates.stateModifiedAt(romId: romId, slot: slot)
    }

    func thumbnail(slot: Int) -> UIImage? {
        guard let data = try? saveStates.readThumbnail(romId: romId, slot: slot) else { return nil }
        return UIImage(data: data)
    }

    func hasUndoSave(slot: Int) -> Bool { saveStates.hasUndoSave(romId: romId, slot: slot) }
    func hasUndoLoad() -> Bool { saveStates.hasUndoLoad(romId: romId) }

    func undoLoadThumbnail() -> UIImage? {
        guard let data = try? saveStates.readUndoLoadThumbnail(romId: romId) else { return nil }
        return UIImage(data: data)
    }

    // MARK: - Lifecycle

    /// - Parameter resumeSlot: Save-state slot to auto-load once emulation is
    ///   live, or `nil` to start fresh. Sequenced after `startEmulation()` and
    ///   loaded while paused, mirroring the in-game menu's load path.
    func start(resumeSlot: Int? = nil) {
        Task { [weak self] in
            guard let self else { return }
            await self.cloudSync?.pullBeforeLaunch()
            await self.waitWhileSuspended()
            // The player may have quit while the pull was still running.
            guard self.phase == .launching else { return }
            self.loadBatteryIfAvailable()
            // First: DeltaCore picks its output volume as the core comes up, and
            // would mute itself if another app still held the audio by then.
            EmulatorAudioSession.activate()
            // Starting the core takes the session to `.playAndRecord`, the slower
            // category to play out of. Left alone on purpose: melonDS opens the DS
            // microphone on the input it provides, and taking it back kills that
            // microphone and rebuilds DeltaCore's audio engine mid start.
            self.mayRun.withLock { $0 = true }
            self.viewController.startEmulation()
            self.emulatorCore?.rate = NativeEmulatorPlaybackRate.normal
            // Assigning this re-runs that volume decision, now without the
            // ring switch muting a console the user deliberately started.
            self.emulatorCore?.audioManager.respectsSilentMode = false
            self.attachExternalControllers()
            // After the core is up: the pad needs something to send its input
            // to, and one that joined before the game started is picked up here.
            SecondControllerManager.shared.setInput(self)
            self.observeControllerConnections()
            self.observeAudioSessionChanges()
            self.recheckOutputVolumeAfterStart()
            self.registerExternalRenderTarget()
            self.phase = .running
            self.onStarted?()
            guard let slot = resumeSlot else { return }
            try? await Task.sleep(nanoseconds: 600_000_000)
            self.viewController.pauseEmulation()
            do {
                try await self.loadState(slot: slot)
            } catch {
                self.logger.error("Resume from slot \(slot) failed: \(error.localizedDescription)")
                self.onResumeFailed?("Couldn't resume from slot \(slot). \(error.localizedDescription)")
            }
            self.viewController.resumeEmulation()
        }
    }

    /// The core must not come up behind the menu or in the background.
    private func waitWhileSuspended() async {
        while isSuspended, phase == .launching {
            try? await Task.sleep(for: .milliseconds(100))
        }
    }

    func pause() {
        isSuspended = true
        mayRun.withLock { $0 = false }
        setFastForwarding(false)
        viewController.pauseEmulation()
        // A pause is often the last thing that runs: iOS can end a backgrounded
        // app without `stop()` ever being called.
        flushBattery()
    }
    func resume() {
        isSuspended = false
        guard phase == .running else { return }
        mayRun.withLock { $0 = true }
        viewController.resumeEmulation()
        // Controller may have (dis)connected while paused in the menu.
        updateOnScreenControlsVisibility()
    }

    /// Re-apply the screen placement after the height changed in the menu.
    func refreshScreenPlacement() {
        viewController.view.setNeedsLayout()
    }

    func stop() {
        // Before `start()` has staged the battery there is nothing of the
        // user's to push, the core holds at most the file it booted from.
        let pushesBattery = phase == .running
        phase = .stopped
        mayRun.withLock { $0 = false }
        setFastForwarding(false)
        SecondControllerManager.shared.setInput(nil)
        detachExternalControllers()
        // Before `core.stop()`: the core must not be torn down while a view of
        // ours is still registered as one of its render targets.
        ExternalDisplayManager.shared.setRenderTarget(nil)
        externalRenderTarget = nil
        NotificationCenter.default.removeObserver(self)
        // Block observers are keyed by token, so the sweep above misses them.
        for observer in audioObservers {
            NotificationCenter.default.removeObserver(observer)
        }
        audioObservers.removeAll()
        guard let core = emulatorCore else { return }
        // The pause goes through DeltaCore's own queue, so a pause it queued in
        // `viewDidDisappear` cannot slip in after `stop()` and wait for a frame
        // forever. Capturing `self` keeps the session and its core alive until then.
        teardown.run({ [viewController] in
            viewController.pauseEmulation()
            core.stop()
        }, then: {
            guard pushesBattery else { return }
            self.pushBatteryAfterStop()
        })
    }

    // MARK: - Audio recovery

    /// DeltaCore decides its mixer volume once, while the core comes up, and
    /// silences itself for the rest of the session if another app happened to
    /// hold the audio at that moment. It never revisits that call: it observes
    /// no interruptions, and a route change only rebuilds its engine, leaving
    /// the volume at zero. So a game started while a podcast was still fading
    /// out stays mute long after the podcast is gone, and a phone call leaves
    /// the session deactivated behind it.
    ///
    /// Both are repaired from the outside rather than in the vendored core:
    /// re-assigning `respectsSilentMode` re-runs DeltaCore's own volume
    /// decision, since `didSet` fires on every assignment, not just on a change.
    private func observeAudioSessionChanges() {
        let center = NotificationCenter.default
        // Audio session notifications arrive on an internal queue, so the
        // notification is inspected there and only the verdict crosses over to
        // the main actor, where everything else here lives.
        audioObservers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            guard Self.isInterruptionEnded(notification) else { return }
            Task { @MainActor in
                // A call leaves the session deactivated behind it, so the
                // category has to be claimed again before the volume is worth
                // re-evaluating.
                EmulatorAudioSession.activate()
                self?.refreshOutputVolume()
            }
        })
        audioObservers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            Task { @MainActor in self?.refreshOutputVolume() }
        })
    }

    private nonisolated static func isInterruptionEnded(_ notification: Notification) -> Bool {
        guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: raw) else { return false }
        return type == .ended
    }

    /// Re-runs DeltaCore's output volume decision, see
    /// `observeAudioSessionChanges()` for why that is needed at all.
    private func refreshOutputVolume() {
        emulatorCore?.audioManager.respectsSilentMode = false
    }

    /// The one case no notification announces: `isOtherAudioPlaying` can still
    /// name the previous app for a moment while iOS tears its session down, so
    /// DeltaCore reads it a beat too early and mutes a game that in fact has the
    /// audio to itself. Nothing fires afterwards to correct that, so the value
    /// is simply read again once things have settled.
    private func recheckOutputVolumeAfterStart() {
        Task { [weak self] in
            // Milliseconds to wait before each re-read, relative to the previous.
            for delay in [500, 2_000] {
                try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000)
                guard let self else { return }
                self.refreshOutputVolume()
            }
        }
    }

    @discardableResult
    func toggleFastForward() -> Bool {
        setFastForwarding(!isFastForwarding)
        return isFastForwarding
    }

    private func setFastForwarding(_ enabled: Bool) {
        isFastForwarding = enabled
        emulatorCore?.rate = NativeEmulatorPlaybackRate.value(isFastForwarding: enabled)
    }

    // MARK: - External display

    /// Registered once the core exists. Whether it actually paints is the display
    /// manager's call, so there is nothing to observe here.
    private func registerExternalRenderTarget() {
        guard let core = emulatorCore else { return }
        let target = DeltaCoreExternalRenderTarget(core: core)
        externalRenderTarget = target
        ExternalDisplayManager.shared.setRenderTarget(target)
    }

    // MARK: - External Controllers

    private func attachExternalControllers() {
        guard let core = emulatorCore else { return }
        var nextIndex = 0
        for controller in ExternalGameControllerManager.shared.connectedControllers {
            controller.playerIndex = nextIndex
            attach(controller, to: core)
            nextIndex += 1
        }
        updateOnScreenControlsVisibility()
    }

    /// Wires one controller to the core and the view controller. Passing the
    /// default mapping through is exactly what `addReceiver(_:)` does, so with
    /// the swap off this stays the behaviour the app always had. While the menu
    /// is open only the menu input is wired, the rest follows when it closes.
    private func attach(_ controller: GameController, to core: EmulatorCore) {
        // Registers itself with the controller's default mapping, on purpose:
        // the menu is about physical buttons, not about what the running
        // system calls them. See NativeMenuInput.
        if drivesMenu(controller) {
            menuInput.attach(to: controller)
        }
        guard !isMenuNavigating else { return }
        let mapping = (faceButtonPreference?.isSwapped ?? false)
            ? FaceButtonInputMapping.swappingFaceButtons(of: controller.defaultInputMapping)
            : controller.defaultInputMapping
        controller.addReceiver(core, inputMapping: mapping)
        controller.addReceiver(viewController, inputMapping: mapping)
    }

    /// Re-applies the face-button swap to every connected controller after it
    /// changed in the in-game menu, live.
    ///
    /// DeltaCore keeps one mapping per receiver in a map table, so calling
    /// `addReceiver` again simply overwrites the previous entry, no
    /// `removeReceiver` in between (which would also drop the receiver for a
    /// frame). What does need care is anything still held: its press was routed
    /// through the old mapping and its release would go to the new target,
    /// leaving the old input stuck down in the core, so held inputs are lifted
    /// before the swap.
    func reloadFaceButtonMapping() {
        guard let core = emulatorCore else { return }
        menuInput.reloadPreferences()
        for controller in ExternalGameControllerManager.shared.connectedControllers {
            releaseHeldInputs(of: controller)
            attach(controller, to: core)
        }
    }

    /// Picks up a menu shortcut changed in the in-game menu, live. Only the combo
    /// is re-read, the controllers stay wired exactly as they are.
    func reloadMenuShortcut() {
        menuInput.reloadPreferences()
    }

    /// Hands the controllers to the in-game menu. The core and the view
    /// controller are unhooked rather than told to ignore input: the core takes
    /// button presses even while paused, and they would land in the first frame
    /// after the menu closes. Held inputs are lifted first for the same reason.
    func beginMenuNavigation() {
        guard !isMenuNavigating else { return }
        if let core = emulatorCore {
            for controller in ExternalGameControllerManager.shared.connectedControllers {
                releaseHeldInputs(of: controller)
                controller.removeReceiver(core)
                controller.removeReceiver(viewController)
            }
        }
        // Only now, so the releases above are not read as menu steps.
        isMenuNavigating = true
        menuInput.isNavigatingMenu = true
    }

    func endMenuNavigation() {
        guard isMenuNavigating else { return }
        isMenuNavigating = false
        menuInput.isNavigatingMenu = false
        guard let core = emulatorCore else { return }
        for controller in ExternalGameControllerManager.shared.connectedControllers {
            attach(controller, to: core)
        }
    }

    /// Only player one opens and steers the menu, like on the libretro engine.
    private func drivesMenu(_ controller: GameController) -> Bool {
        controller.playerIndex == 0
    }

    /// A press routed to one receiver set must not have its release go to
    /// another, or the input stays stuck down in the core.
    private func releaseHeldInputs(of controller: GameController) {
        for input in controller.activatedInputs.keys {
            controller.deactivate(input)
        }
    }

    private func detachExternalControllers() {
        // Unconditional: the core can already be gone when a session is torn down
        // early, and a button held at that point must not survive into the next one.
        menuInput.reset()
        guard let core = emulatorCore else { return }
        for controller in ExternalGameControllerManager.shared.connectedControllers {
            controller.removeReceiver(core)
            controller.removeReceiver(viewController)
            menuInput.detach(from: controller)
        }
    }

    private func observeControllerConnections() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(externalControllerDidConnect(_:)),
            name: .externalGameControllerDidConnect,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(externalControllerDidDisconnect(_:)),
            name: .externalGameControllerDidDisconnect,
            object: nil
        )
        #if DEBUG
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(simulatedControllerChanged),
            name: .emulatorSimulatedControllerChanged,
            object: nil
        )
        #endif
    }

    #if DEBUG
    @objc private func simulatedControllerChanged() {
        updateOnScreenControlsVisibility()
        refreshScreenPlacement()
    }
    #endif

    @objc private func externalControllerDidConnect(_ notification: Notification) {
        guard let controller = notification.object as? GameController,
              let core = emulatorCore else { return }
        // The manager already lists the new controller, and can announce one that
        // is attached already. Counting it as taken would push it to player two.
        let usedIndexes = Set(ExternalGameControllerManager.shared.connectedControllers
            .filter { !$0.isEqual(controller) }
            .compactMap { $0.playerIndex })
        var nextIndex = 0
        while usedIndexes.contains(nextIndex) { nextIndex += 1 }
        controller.playerIndex = nextIndex
        attach(controller, to: core)
        updateOnScreenControlsVisibility()
    }

    @objc private func externalControllerDidDisconnect(_ notification: Notification) {
        guard let controller = notification.object as? GameController,
              let core = emulatorCore else { return }
        controller.removeReceiver(core)
        controller.removeReceiver(viewController)
        if drivesMenu(controller) {
            menuInput.detach(from: controller)
        }
        updateOnScreenControlsVisibility()
    }

    private func updateOnScreenControlsVisibility() {
        let hide = shouldHideOnScreenControls
        viewController.controllerView?.isHidden = hide
        // Drag-to-move is only available when the touch skin is out of the way.
        (viewController as? RommGameViewController)?.isScreenDragEnabled = hide
        onControlsHiddenChanged?(hide)
        updatePhoneVideoVisibility()
    }

    /// Hide the on-screen buttons when a physical controller is connected — a
    /// standalone menu button takes over and the game becomes draggable.
    private var shouldHideOnScreenControls: Bool {
        EmulatorControllerState.isConnected
    }

    /// Recomputes whether the phone's picture should be hidden, so the in-game toggle applies live.
    func updatePhoneVideoVisibility() {
        let hidden = ExternalDisplayManager.shared.isPhoneVideoHidden(areTouchControlsHidden: shouldHideOnScreenControls)
        (viewController as? RommGameViewController)?.isPhoneVideoHidden = hidden
    }

    // MARK: - Save / Load

    /// The menu is already reachable while the battery save is still loading.
    /// A state taken from a core without a game would replace a good one.
    private func requireRunningGame() throws {
        guard phase == .running else { throw SaveStateCaptureError.gameNotRunning }
    }

    func saveState(slot: Int) async throws {
        try requireRunningGame()
        guard let core = emulatorCore else { return }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("state-\(UUID().uuidString).dltastate")
        core.saveSaveState(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let data = try await settledStateData(at: tmp)
        // Rotate only once the new state is in hand, so a failed capture
        // cannot destroy what was already there.
        try saveStates.backupSlotForUndoSave(romId: romId, slot: slot)
        try saveStates.writeState(romId: romId, slot: slot, data: data)
        let thumb = currentThumbnailPNG()
        if let thumb {
            try saveStates.writeThumbnail(romId: romId, slot: slot, data: thumb)
        }
        cloudSync?.pushState(slot: slot)
    }

    func loadState(slot: Int) async throws {
        try requireRunningGame()
        guard let core = emulatorCore else { return }
        let appGameType = DeltaGameType(gameTypeIdentifier: gameType.rawValue)
        guard let data = try saveStates.readStateForLoading(romId: romId, slot: slot, gameType: appGameType) else { return }
        try await captureUndoLoadSnapshot(core: core)
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("state-\(UUID().uuidString).dltastate")
        try data.write(to: tmp)
        try core.load(SaveState(fileURL: tmp, gameType: gameType))
        try? FileManager.default.removeItem(at: tmp)
    }

    func undoSave(slot: Int) throws {
        _ = try saveStates.restoreSlotFromUndoSave(romId: romId, slot: slot)
    }

    func undoLoad() throws {
        try requireRunningGame()
        guard let core = emulatorCore else { return }
        guard let data = try saveStates.readUndoLoadState(romId: romId) else { return }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("state-\(UUID().uuidString).dltastate")
        try data.write(to: tmp)
        try core.load(SaveState(fileURL: tmp, gameType: gameType))
        try? FileManager.default.removeItem(at: tmp)
        try saveStates.clearUndoLoad(romId: romId)
    }

    // MARK: - Helpers

    private func currentThumbnailPNG() -> Data? {
        guard let image = emulatorCore?.videoManager.snapshot() else { return nil }
        return image.pngData()
    }

    private func captureUndoLoadSnapshot(core: EmulatorCore) async throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("undoload-\(UUID().uuidString).dltastate")
        core.saveSaveState(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let data = try await settledStateData(at: tmp)
        let thumb = currentThumbnailPNG()
        try saveStates.writeUndoLoadSnapshot(romId: romId, stateData: data, thumbnailData: thumb)
    }

    /// Mupen64Plus queues the gzip write on a worker thread and reports done
    /// before the bytes land, so wait for the file to stop growing.
    private func settledStateData(at url: URL) async throws -> Data {
        let pollInterval: UInt64 = 50_000_000
        let deadline = Date().addingTimeInterval(15)
        var previousSize: UInt64?

        while Date() < deadline {
            let size = fileSize(at: url)
            if let size, size > 0, size == previousSize {
                let data = try Data(contentsOf: url)
                // A write resuming mid-read would hand back another torso.
                if fileSize(at: url) == UInt64(data.count) { return data }
                previousSize = nil
            } else {
                previousSize = size
            }
            try? await Task.sleep(nanoseconds: pollInterval)
        }

        throw SaveStateCaptureError.incomplete
    }

    private func fileSize(at url: URL) -> UInt64? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes?[.size] as? NSNumber)?.uint64Value
    }

    // MARK: - Battery

    private var batteryFile: CoreBatteryFile {
        CoreBatteryFile(
            url: Game(fileURL: gameURL, type: gameType).gameSaveURL,
            romId: romId,
            saveStates: saveStates
        )
    }

    private func loadBatteryIfAvailable() {
        guard case .adoptedCoreFile(let data) = batteryFile.stage(adapt: adaptBatteryForCore) else { return }
        logger.info("Kept the core's newer battery save over the stored one")
        cloudSync?.pushBattery(data: data)
    }

    /// VBA-M (`CPUReadBatteryFile`) routes the .sav purely by file size:
    /// 0x20000 → Flash 128K, 0x10000 → Flash 64K, 0x8000 → SRAM, 0x2000/0x200
    /// → EEPROM. RomM/RetroArch-Saves are usually padded to 128KB regardless
    /// of cart type, so a 128KB blob is always loaded into the Flash region —
    /// which is the wrong memory for SRAM/EEPROM carts. We sniff the ROM for
    /// the standard "SRAM_", "EEPROM_", "FLASH…_" markers and trim the blob
    /// down (or pad up) to the size VBA-M will recognize for this cart.
    private func adaptBatteryForCore(raw: Data) -> Data {
        guard gameType == .gba else { return raw }
        guard let expected = expectedGBASaveSize() else { return raw }
        if raw.count == expected { return raw }
        if raw.count > expected {
            return raw.prefix(expected)
        }
        var padded = raw
        padded.append(Data(repeating: 0xFF, count: expected - raw.count))
        return padded
    }

    /// Returns the file size VBA-M's `CPUReadBatteryFile` expects for the
    /// current ROM's cart type, or `nil` if the ROM can't be inspected.
    private func expectedGBASaveSize() -> Int? {
        guard let rom = try? Data(contentsOf: gameURL, options: .mappedIfSafe) else { return nil }
        let markers: [(String, Int)] = [
            ("FLASH1M_", 0x20000),
            ("FLASH512_", 0x10000),
            ("EEPROM_", 0x2000),
            ("SRAM_", 0x8000),
            ("FLASH", 0x10000)
        ]
        for (needle, size) in markers {
            if rom.range(of: Data(needle.utf8)) != nil {
                return size
            }
        }
        return nil
    }

    /// The core already wrote the battery while stopping, so this only collects
    /// it. Also pushes a save the store already had, so a push that failed
    /// earlier, offline for example, gets retried.
    private func pushBatteryAfterStop() {
        guard let battery = batteryFile.collect() else { return }
        cloudSync?.pushBattery(data: battery.data)
    }

    private func flushBattery() {
        // If the view disappears before startEmulation() runs, the core is still
        // .stopped and save() dereferences NULL (EXC_BAD_ACCESS in N64/GPGX).
        guard let core = emulatorCore, core.state != .stopped else { return }
        core.save()
        guard let battery = batteryFile.collect(), battery.isNew else { return }
        cloudSync?.pushBattery(data: battery.data)
    }
}

// MARK: - Second player over the network

extension NativeEmulatorSession: PSecondPlayerInput {

    func setSecondPlayerConnected(_ connected: Bool) {
        if connected {
            attachRemoteController()
        } else {
            detachRemoteController()
        }
    }

    func setSecondPlayerButton(_ button: RemoteGamepadButton, pressed: Bool) {
        remoteController?.set(button, pressed: pressed)
    }

    private func attachRemoteController() {
        guard remoteController == nil, let core = emulatorCore else { return }
        let controller = RemoteGameController(
            name: SecondControllerManager.shared.padName ?? "Remote pad",
            playerIndex: Self.remotePadPlayer
        )
        // Only the core, not the game view controller: the menu input belongs to
        // whoever holds the phone the game runs on.
        controller.addReceiver(core, inputMapping: controller.defaultInputMapping)
        remoteController = controller
    }

    private func detachRemoteController() {
        guard let controller = remoteController else { return }
        controller.releaseAll()
        if let core = emulatorCore {
            controller.removeReceiver(core)
        }
        remoteController = nil
    }
}
#endif
