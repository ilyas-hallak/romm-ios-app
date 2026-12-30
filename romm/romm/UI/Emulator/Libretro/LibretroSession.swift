import Foundation
import UIKit
import GameController
import os

@MainActor
final class LibretroSession: NSObject {

    private let gameURL: URL
    private let core: LibretroCore
    private let romId: Int
    private let saveStates: PEmulatorSaveStatesUseCase
    private let findROMsByFileStem: PFindROMsByFileStemUseCase
    private let aspectRatioPreference: PLibretroAspectRatioPreference
    let screenPositionPreference: PEmulatorScreenPositionPreference
    private let rumblePreference: PRumblePreference?
    private let analogSticksPreference: PAnalogSticksPreference?
    private let ps1ResolutionPreference: PPS1ResolutionPreference?
    private let picturePreference: PPicturePreference?
    private let rewindPreference: PRewindPreference?
    private let cloudSync: CloudSaveSyncService?
    private let frontend = LibretroFrontend.shared

    // MARK: - Rewind
    // Built once the core is up (see `startCore`): sizing its buffer reads the
    // core's actual frame rate, and it is PS1-only for now. `internal` rather
    // than `private` so `LibretroSession+Rewind.swift` can reach it without
    // overlapping the input-bridge files the controller combo lives in.
    var rewindController: LibretroRewindController?

    private let discSource: PGameDiscSource?
    private var discDrive: LibretroDiscDrive?
    private var closeTrayTask: Task<Void, Never>?
    /// Something the player should know about that did not come from a button.
    var onNotice: ((String) -> Void)?

    // MARK: - Rumble
    // Shared between iOS and tvOS: a tvOS session always has a physical
    // controller, so the controller-haptics path in `RumbleOutput` is the one
    // that fires there, the iOS-only device-haptics fallback simply never
    // gets reached.
    private let rumbleOutput = RumbleOutput()
    /// Whether rumble is actually running for this session (switched on and a
    /// core that reports it). The in-game menu only offers the intensity when
    /// this is true, a slider that does nothing would be worse than none.
    private(set) var isRumbleActive = false

    /// Only PlayStation lets the player choose between the plain pad and the
    /// one with two sticks. PSP always has its stick.
    var offersAnalogSticks: Bool { core == .pcsxRearmed }
    /// The aspect ratio preference only applies to PlayStation, every other
    /// core is shown in its own shape.
    var offersAspectRatioChoice: Bool { core == .pcsxRearmed }
    private var usesAnalogSticks: Bool {
        Self.usesAnalogSticks(core: core, analogSticksPreference: analogSticksPreference)
    }

    private static func usesAnalogSticks(core: LibretroCore, analogSticksPreference: PAnalogSticksPreference?) -> Bool {
        core == .pcsxRearmed && (analogSticksPreference?.isEnabled ?? false)
    }

    /// Whether the pause menu offers the 1x/2x internal-resolution choice.
    /// PlayStation only, same gate as the aspect ratio preference above.
    var offersPS1ResolutionChoice: Bool { core == .pcsxRearmed }

    /// Whether the pause menu offers sharp or classic scaling. 2D cores only:
    /// PlayStation, PSP, N64 and Dreamcast keep their own path.
    var offersPictureChoice: Bool {
        picturePreference != nil && ![.pcsxRearmed, .ppsspp, .mupen64plusNext, .flycast].contains(core)
    }

    var onMenuRequested: (() -> Void)?
    /// Menu steps from player one's pad while the menu is open. The other
    /// players are muted then, but cannot steer it.
    var onMenuCommand: ((EmulatorMenuCommand) -> Void)?
    /// Reports whether the on-screen touch controls are currently hidden, so the
    /// SwiftUI layer can show a standalone menu button in their place.
    var onControlsHiddenChanged: ((Bool) -> Void)?
    /// A Select-held hotkey just fired, so the player sees a brief confirmation.
    var onHotkeyFeedback: ((ControllerHotkeyFeedback) -> Void)?
    /// How far along a held rewind is, for the TV overlay. `nil` while it
    /// isn't active, which the overlay reads as "hide".
    var onRewindProgress: ((LibretroRewindController.RewindProgress?) -> Void)?
    /// Opts player one's pad into the Select-held hotkeys (quick save on
    /// Select+R1, quick load on Select+L1) and the hold-to-rewind and
    /// hold-to-fast-forward buttons, see `SpeedHotkeys`.
    /// Off by default: this is a tvOS convenience for a physical-controller-only
    /// player, not something an iOS session should pick up unasked.
    private let enableControllerHotkeys: Bool

    let viewController: LibretroGameViewController

    #if !os(tvOS)
    /// Owned here so the display manager can hold it weakly: the target must not
    /// outlive the session it paints from.
    private var externalRenderTarget: LibretroExternalRenderTarget?
    #endif

    // MARK: - Physical controller input bridges
    /// One bridge per libretro player, built once and re-pointed as controllers
    /// come and go.
    private let controllerInputs: [LibretroControllerInput]
    /// The controller wired to each bridge, in player order.
    private var attachedControllers: [GCController?]
    #if !os(tvOS)
    /// Whether a phone on the network is playing as the second player.
    private var hasRemotePad = false
    #endif
    private var isStopped = false
    /// Remembered because a pause can arrive before the core is up, while the
    /// save is still being pulled.
    private var isPauseRequested = false
    /// The slot `start` still has to load. Cleared when the player loads another
    /// state or restarts from the menu first, that choice wins.
    private var pendingResumeSlot: Int?
    /// Flushing before the stored save reached the core would treat whatever
    /// file is lying around as this game's progress.
    private var isBatteryStaged = false

    // MARK: - Display refresh rate (tvOS)
    // Matches the TV's panel rate to the core (PAL 50 Hz games): iOS has no
    // system display to retime, so only tvOS actually drives this. The public
    // members below stay un-guarded: `TV/` views live in a shared source
    // group and compile on both platforms, so they need a symbol to call on
    // iOS too, even though nothing there ever uses it.
    #if os(tvOS)
    private let displayRefreshRateMatcher = DisplayRefreshRateMatcher(
        matcher: SystemDisplayCriteriaMatcher(),
        hintPreference: UserDefaultsPALFrameRateHintPreferenceStore()
    )
    #endif

    /// Whether the one-time "turn on Match Frame Rate" hint is worth showing
    /// in the pause menu right now. Always `false` on iOS.
    var shouldShowPALFrameRateHint: Bool {
        #if os(tvOS)
        displayRefreshRateMatcher.shouldShowHint
        #else
        false
        #endif
    }

    func dismissPALFrameRateHint() {
        #if os(tvOS)
        displayRefreshRateMatcher.dismissHint()
        #endif
    }

    /// Called when the app leaves the foreground: the game keeps running, it
    /// just shouldn't hold the TV in a display mode behind another app.
    func suspendPALFrameRateMatch() {
        #if os(tvOS)
        displayRefreshRateMatcher.suspend()
        #endif
    }

    func resumePALFrameRateMatchIfNeeded() {
        #if os(tvOS)
        displayRefreshRateMatcher.resumeIfNeeded()
        #endif
    }

    init(
        gameURL: URL,
        core: LibretroCore,
        romId: Int,
        saveStates: PEmulatorSaveStatesUseCase,
        findROMsByFileStem: PFindROMsByFileStemUseCase,
        aspectRatioPreference: PLibretroAspectRatioPreference,
        screenPositionPreference: PEmulatorScreenPositionPreference,
        menuShortcutPreference: PEmulatorMenuShortcutPreference? = nil,
        faceButtonSwap: PGamepadFaceButtonSwap? = nil,
        rumblePreference: PRumblePreference? = nil,
        analogSticksPreference: PAnalogSticksPreference? = nil,
        ps1ResolutionPreference: PPS1ResolutionPreference? = nil,
        picturePreference: PPicturePreference? = nil,
        rewindPreference: PRewindPreference? = nil,
        speedHotkeysPreference: PSpeedHotkeysPreference? = nil,
        cloudSync: CloudSaveSyncService? = nil,
        discSource: PGameDiscSource? = nil,
        enableControllerHotkeys: Bool = false
    ) {
        self.gameURL = gameURL
        self.core = core
        self.romId = romId
        self.saveStates = saveStates
        self.findROMsByFileStem = findROMsByFileStem
        self.aspectRatioPreference = aspectRatioPreference
        self.screenPositionPreference = screenPositionPreference
        self.rumblePreference = rumblePreference
        self.analogSticksPreference = analogSticksPreference
        self.ps1ResolutionPreference = ps1ResolutionPreference
        self.picturePreference = picturePreference
        self.rewindPreference = rewindPreference
        self.cloudSync = cloudSync
        self.discSource = discSource
        self.enableControllerHotkeys = enableControllerHotkeys
        #if !os(tvOS)
        self.externalRenderTarget = nil
        #endif
        #if os(tvOS)
        self.viewController = LibretroGameViewController(
            core: core,
            aspectRatioPreference: aspectRatioPreference,
            screenPositionPreference: screenPositionPreference
        )
        #else
        self.viewController = LibretroGameViewController(
            controllerLayout: .forCore(
                core,
                analogSticks: Self.usesAnalogSticks(core: core, analogSticksPreference: analogSticksPreference)
            ),
            gameURL: gameURL,
            core: core,
            aspectRatioPreference: aspectRatioPreference,
            screenPositionPreference: screenPositionPreference
        )
        #endif
        // The bridges must be created before super.init() because stored
        // properties must be initialised before the instance escapes.
        // onMenuRequested is wired after super.init() once self is available.
        self.controllerInputs = (0..<LibretroFrontend.maxPlayers).map { player in
            LibretroControllerInput(
                frontend: LibretroFrontend.shared,
                player: player,
                menuShortcutPreference: menuShortcutPreference,
                faceButtonSwap: faceButtonSwap,
                speedHotkeysPreference: speedHotkeysPreference
            )
        }
        self.attachedControllers = Array(repeating: nil, count: LibretroFrontend.maxPlayers)
        super.init()
        #if os(tvOS)
        // No touch overlay to tap on tvOS: the pause menu opens from the
        // system Menu button / the controller's own Menu button instead, both
        // of which arrive as a `.menu` press on the container view controller.
        self.viewController.onMenuPressed = { [weak self] in
            self?.onMenuRequested?()
        }
        #else
        self.viewController.controllerView.onMenuTapped = { [weak self] in
            self?.onMenuRequested?()
        }
        self.viewController.onControlsHiddenChanged = { [weak self] hidden in
            self?.onControlsHiddenChanged?(hidden)
        }
        #endif

        // Forward menu requests from the optional controller shortcut combo.
        // Only from player one: a second player pressing their own combo would
        // pause a game that is not theirs to pause.
        controllerInputs[0].onMenuRequested = { [weak self] in
            self?.onMenuRequested?()
        }
        controllerInputs[0].onMenuCommand = { [weak self] command in
            self?.onMenuCommand?(command)
        }
        if enableControllerHotkeys {
            controllerInputs[0].hotkeys = self
        }

        // Wire connect/disconnect so the input bridge stays in sync.
        var names: [NSNotification.Name] = [.GCControllerDidConnect, .GCControllerDidDisconnect]
        #if DEBUG && !os(tvOS)
        // Lets the simulator's debug controller toggle (iOS only) exercise
        // this path without a real controller attached.
        names.append(.emulatorSimulatedControllerChanged)
        #endif
        for name in names {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleControllerConnectionChanged),
                name: name,
                object: nil
            )
        }

        // Attach to any controller that is already connected at launch.
        attachConnectedControllers()
    }

    // MARK: - Lifecycle

    /// - Parameter resumeSlot: Save-state slot to auto-load once the core is
    ///   running, or `nil` to start fresh. The load is sequenced after the core
    ///   is loaded and performed while paused — the same safe path the in-game
    ///   menu uses. Loading into a running core makes pcsx_rearmed reject
    ///   `retro_unserialize`, so this must not race the boot.
    func start(resumeSlot: Int? = nil) {
        pendingResumeSlot = resumeSlot
        let videoView = viewController.videoView
        videoView.coreIdentifier = core.rawValue
        frontend.videoSink = videoView
        reloadPictureMode()

        #if !os(tvOS)
        // Feed an external display the same frames. The manager decides when,
        // this only says how. Meaningless on tvOS: the device this code runs
        // on already is the TV.
        let target = LibretroExternalRenderTarget(videoView: videoView)
        externalRenderTarget = target
        ExternalDisplayManager.shared.setRenderTarget(target)
        #endif

        Task { [weak self] in
            guard let self else { return }
            await self.cloudSync?.pullBeforeLaunch()
            // The player may have quit while the pull was still running.
            guard !self.isStopped else { return }
            self.stageBatteryForCore()
            self.startCore()
            #if !os(tvOS)
            // After the core is up: port two is a call into it, and a pad that
            // joined before the game started still has to be picked up. Phone
            // as Controller is an iOS-only feature (it pairs an iPhone to a TV
            // session), out of scope here.
            SecondControllerManager.shared.setInput(self)
            #endif
            if self.isPauseRequested { self.frontend.pause() }
            guard resumeSlot != nil else { return }
            // Give the core a few frames so its serialize size is initialized,
            // then load while paused. None run while the player is paused.
            while self.isPauseRequested, !self.isStopped {
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !self.isStopped, let slot = self.pendingResumeSlot else { return }
            self.frontend.pause()
            do {
                try self.loadState(slot: slot)
            } catch {
                print("[Libretro] resume from slot \(slot) failed: \(error.localizedDescription)")
                if let error = error as? LibretroDiscError {
                    self.onNotice?(error.localizedDescription)
                }
            }
            if !self.isPauseRequested { self.frontend.resume() }
        }
    }

    /// Copies the canonical battery file out of `PSaveStore` into the libretro
    /// save directory so the core actually loads it on `retro_load_game`.
    /// Without this step, freshly pulled cloud saves are written to
    /// `Saves/<romId>/battery.sav` but the libretro core reads
    /// `LibretroSaves/<romId>-<stem>.srm`, two different files, so the save
    /// never reaches the running game.
    private func stageBatteryForCore() {
        isBatteryStaged = true
        legacySRAMFile.migrate()
        guard case .adoptedCoreFile(let data) = batteryFile.stage() else { return }
        print("[Libretro] kept the newer .srm over the stored battery (\(data.count) bytes)")
        cloudSync?.pushBattery(data: data)
    }

    private var batteryFile: CoreBatteryFile {
        CoreBatteryFile(url: sramURL, romId: romId, saveStates: saveStates)
    }

    private var legacySRAMFile: LegacySRAMFile {
        let stem = gameURL.deletingPathExtension().lastPathComponent
        return LegacySRAMFile(
            legacyURL: libretroSaveDirectory().appendingPathComponent("\(stem).srm"),
            url: sramURL,
            romId: romId,
            saveStates: saveStates,
            findROMsByFileStem: findROMsByFileStem
        )
    }

    /// All cores share one save directory, so the rom id keeps two games with
    /// the same file name apart.
    private var sramURL: URL {
        let stem = gameURL.deletingPathExtension().lastPathComponent
        return libretroSaveDirectory().appendingPathComponent("\(romId)-\(stem).srm")
    }

    // MARK: - HW-Render Meilenstein 1 (TEMPORAER)

    /// Schaltet den roten-Bildschirm-Test statt der echten Core-Startlogik ein.
    /// Beweist EAGL-Kontext + FBO + glReadPixels + Y-Flip + RGBA-CGImage-Mapping
    /// isoliert, ohne libretro-Core. Wird in Meilenstein 3 durch echte
    /// HW-Frames ersetzt. Zum Testen auf `true` setzen, danach wieder `false`.
    /// Bewusst hier isoliert, damit die bestehende Software-Pipeline unberuehrt
    /// bleibt.
    private static let hwRenderMilestone1Test = false

    /// Erzeugt einen roten FBO-Frame ueber den HW-Pfad und schickt ihn an den
    /// bestehenden Video-Sink (Software-Blit). Reines Debugging fuer M1.
    private func runHWRenderMilestone1Test() {
        let width = 640
        let height = 480

        guard hwRenderMakeContext() else {
            print("[HWRender] M1: Kontext-Erzeugung fehlgeschlagen")
            viewController.showError("HW-Render M1: GL-Kontext fehlgeschlagen")
            return
        }
        hwRenderSetupFramebuffer(Int32(width), Int32(height))

        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let ok = buffer.withUnsafeMutableBufferPointer { ptr -> Bool in
            hwRenderClearAndReadback(ptr.baseAddress, Int32(width), Int32(height))
        }
        guard ok else {
            print("[HWRender] M1: Readback fehlgeschlagen")
            viewController.showError("HW-Render M1: Readback fehlgeschlagen")
            return
        }

        print("[HWRender] M1: Testmuster-Frame an Video-Sink (\(width)x\(height))")
        buffer.withUnsafeBufferPointer { ptr in
            frontend.videoSink?.libretroDidProduceFrame(
                data: ptr.baseAddress,
                width: UInt32(width),
                height: UInt32(height),
                pitch: width * 4,
                pixelFormat: .rgba8888
            )
        }
    }

    private func startCore() {
        // TEMPORAER (Meilenstein 1): den roten-Bildschirm-Test statt des echten
        // Cores fahren. Laesst die Software-Core-Pipeline unangetastet.
        if Self.hwRenderMilestone1Test {
            runHWRenderMilestone1Test()
            return
        }

        do {
            let corePath = try locateCoreDylib()
            let systemDirURL = libretroSystemDirectory()
            let systemDir = systemDirURL.path
            let saveDir = libretroSaveDirectory().path
            print("[Libretro] core=\(corePath)")
            print("[Libretro] system=\(systemDir) save=\(saveDir)")

            // PPSSPP reads its runtime assets from <systemDir>/PPSSPP/ and only
            // warns when they are absent. They ship in the app bundle, so put
            // them in place before retro_init reads the system directory. No-op
            // once the files are there; other cores never touch this path.
            if core == .ppsspp {
                PPSSPPAssetsInstaller.installIfNeeded(into: systemDirURL)
            }

            // pcsx_rearmed only reports rumble on a DualShock port, and that port
            // also changes what the core expects from us. The preference is read
            // once here, never per frame.
            let preference = rumblePreference
            let rumbleActive = (preference?.isEnabled ?? false) && core == .pcsxRearmed
            let portDevice = Self.playerOneDevice(rumble: rumbleActive, analogSticks: usesAnalogSticks)

            #if os(tvOS)
            // Must be wired before `load()`: it already fires this once for
            // the core's starting rate, before this call returns.
            frontend.onCoreFPSChanged = { [weak self] fps in
                self?.displayRefreshRateMatcher.coreFPSChanged(to: fps)
            }
            #endif

            frontend.ps1EnhancedResolution = offersPS1ResolutionChoice
                && (ps1ResolutionPreference?.isEnhanced(forRomId: romId) ?? false)

            try frontend.load(
                core: core,
                corePath: corePath,
                gamePath: gameURL.path,
                systemDir: systemDir,
                saveDir: saveDir,
                sramURL: sramURL,
                portDevice: portDevice
            )

            if core == .pcsxRearmed {
                discDrive = LibretroDiscDrive(control: frontend, source: discSource)
            }

            // Only after the core is up, so a failed load leaves no haptics
            // engine running and no hook dangling on the shared frontend. The
            // hook just has to be in place before the first frame runs.
            if rumbleActive, let preference {
                isRumbleActive = true
                rumbleOutput.scale = preference.intensity.scale
                rumbleOutput.start()
                rumbleOutput.attach(controller: attachedControllers.first ?? nil)
                frontend.onRumbleChanged = { [weak self] strong, weak in
                    self?.rumbleOutput.setMotors(strong: strong, weak: weak)
                }
                print("[Libretro] rumble enabled (\(preference.intensity.rawValue))")
            }

            frontend.onInputPoll = { [weak self] in
                self?.controllerInputs.forEach { $0.pollPad() }
            }

            if Self.recordsRewind(core: core, preference: rewindPreference, hotkeysEnabled: enableControllerHotkeys) {
                let controller = LibretroRewindController(frontend: frontend)
                controller.onProgress = { [weak self] progress in self?.onRewindProgress?(progress) }
                controller.onNothingToRewind = { [weak self] in self?.onHotkeyFeedback?(.rewindUnavailable) }
                rewindController = controller
            }

            switchPadToAnalogIfNeeded()
            frontend.startRunLoop()
        } catch let error as LibretroFrontend.FrontendError {
            print("[Libretro] start failed: \(error.diagnosticDescription)")
            viewController.showError(error.localizedDescription)
        } catch {
            print("[Libretro] start failed: \(error.localizedDescription)")
            viewController.showError(error.localizedDescription)
        }
    }

    func pause() {
        isPauseRequested = true
        // Stop a rewind in progress first: it already paused the frontend
        // itself, calling `frontend.pause()` again here is then a no-op.
        rewindController?.cancelWithoutResuming()
        frontend.pause()
        // A pause is often the last thing that runs: iOS can end a backgrounded
        // app without `stop()` ever being called.
        flushBatteryFromSaveDir(pushesUnchanged: false)
    }
    func resume() {
        isPauseRequested = false
        frontend.resume()
    }

    /// Hands the pads to the in-game menu. The frontend keeps reading the
    /// button state while paused, so the bridges stop writing to it.
    func beginMenuNavigation() {
        controllerInputs.forEach { $0.isNavigatingMenu = true }
    }

    func endMenuNavigation() {
        controllerInputs.forEach { $0.isNavigatingMenu = false }
    }

    #if !os(tvOS)
    /// Re-applies the hidden-video state on returning to the foreground.
    /// A background trip can rebuild the external display scene without
    /// `isActive` changing, so waiting for that publisher alone is not enough.
    func updatePhoneVideoVisibility() {
        viewController.updatePhoneVideoVisibility()
    }
    #endif

    // MARK: - Physical controller input

    @objc private func handleControllerConnectionChanged() {
        // Release every button that might be latched on an outgoing controller
        // before re-evaluating; prevents permanently-stuck inputs across
        // connect/disconnect events.
        detachControllers()
        attachConnectedControllers()
    }

    private func detachControllers() {
        for (player, input) in controllerInputs.enumerated() {
            input.detach(from: attachedControllers[player])
            attachedControllers[player] = nil
        }
        // Back to the device haptics until a controller shows up again (a
        // tvOS session always has a controller, so this is only ever reached
        // between a disconnect and the next attach there).
        rumbleOutput.attach(controller: nil)
    }

    /// Hands out the players in the order the system lists the controllers, so
    /// a second pad joins as player two. Filtered to controllers that actually
    /// have an extended gamepad profile: on tvOS the Siri Remote shows up as a
    /// `GCController` too (micro gamepad only), and must not steal a player
    /// slot from a real pad — it only ever drives menu navigation, which the
    /// system's own focus engine already gives it for free.
    private func attachConnectedControllers() {
        let controllers = GCController.controllers()
            .filter { $0.extendedGamepad != nil }
            .prefix(LibretroFrontend.maxPlayers)
        for (player, controller) in controllers.enumerated() {
            attachedControllers[player] = controller
            controllerInputs[player].attach(to: controller)
            print("[Libretro] controller attached as player \(player + 1): \(controller.vendorName ?? "unknown")")
        }
        // Rumble follows whoever holds player one.
        rumbleOutput.attach(controller: attachedControllers.first ?? nil)
        updateSecondPlayerPort()
    }

    /// Plugs port two in or out, from whichever of the two second players is
    /// there: another gamepad, or (iOS only) a phone on the network.
    private func updateSecondPlayerPort() {
        #if os(tvOS)
        frontend.setSecondPlayerConnected(attachedControllers[1] != nil)
        #else
        frontend.setSecondPlayerConnected(hasRemotePad || attachedControllers[Self.remotePadPlayer] != nil)
        #endif
    }

    func reloadAspectRatio() {
        viewController.applyAspectConstraints()
    }

    /// The family of player one's pad, `nil` when none is attached or it
    /// cannot be told.
    var playerOneControllerLayout: ControllerLayout? {
        attachedControllers.first?.flatMap(ControllerLayout.detect)
    }

    /// Whether player one's sticks can be clicked. `true` without a pad, so
    /// nothing is hidden before one is connected.
    var playerOneHasStickClicks: Bool {
        attachedControllers.first??.extendedGamepad?.hasStickClicks ?? true
    }

    /// Picks up the face-button swap and the menu shortcut changed in the
    /// in-game menu, live. Both only affect how the input bridge reads the pad,
    /// so nothing about the running core has to be touched.
    func reloadControllerPreferences() {
        for (player, input) in controllerInputs.enumerated() {
            input.reloadPreferences(for: attachedControllers[player])
        }
    }

    /// Picks up the picture mode from the pause menu, live: the next frame,
    /// and the one behind the menu right away, is drawn in it.
    func reloadPictureMode() {
        guard offersPictureChoice, let picturePreference else { return }
        viewController.videoView.pictureMode = picturePreference.mode(forRomId: romId)
    }

    /// Picks up the analog stick switch from the in-game menu (iOS) or the
    /// quick menu's settings overlay (tvOS), live: the core gets the matching
    /// pad in port one. iOS also has a touch layout to update; tvOS has no
    /// touch overlay to lay out.
    func reloadAnalogSticks() {
        guard offersAnalogSticks else { return }
        #if !os(tvOS)
        viewController.controllerView.layout = .forCore(core, analogSticks: usesAnalogSticks)
        #endif
        let device = Self.playerOneDevice(rumble: isRumbleActive, analogSticks: usesAnalogSticks)
        frontend.setPlayerOneDevice(device)
        if usesAnalogSticks {
            switchPadToAnalogIfNeeded()
        } else if device == LibretroABI.DEVICE_PSE_DUALSHOCK {
            // Rumble keeps the port on the DualShock even with sticks off, so the
            // pad itself also needs to be switched back to digital.
            frontend.requestDualShockMode(analog: false)
        }
    }

    /// Needed after every load and pad swap: both leave the DualShock in
    /// whatever mode the core or the save state brings, mostly digital.
    private func switchPadToAnalogIfNeeded() {
        guard usesAnalogSticks else { return }
        frontend.requestDualShockMode(analog: true)
    }

    /// Recording serializes the core every few frames, so it only runs where
    /// the Select+L2 hotkey can use it. The iPhone player has no such hotkey.
    static func recordsRewind(core: LibretroCore, preference: PRewindPreference?, hotkeysEnabled: Bool) -> Bool {
        hotkeysEnabled && core.supportsRewind && (preference?.isEnabled ?? true)
    }

    /// Sticks and rumble both only exist on the DualShock, without either the
    /// plain pad keeps the old behaviour for every PlayStation title.
    static func playerOneDevice(rumble: Bool, analogSticks: Bool) -> UInt32 {
        rumble || analogSticks ? LibretroABI.DEVICE_PSE_DUALSHOCK : LibretroABI.DEVICE_JOYPAD
    }

    /// Picks up an intensity changed from the in-game menu, live. Only the
    /// scale is re-read: the on/off switch decides the controller port at load
    /// time and cannot be flipped while the core is running.
    func reloadRumbleIntensity() {
        guard isRumbleActive, let preference = rumblePreference else { return }
        rumbleOutput.scale = preference.intensity.scale
    }

    func stop() {
        isStopped = true
        // Its own display link, invalidate it before the frontend tears down
        // or a stray tick could call into the dylib after `dlclose`.
        rewindController?.cancelWithoutResuming()
        rewindController = nil
        // Detach both input sides before tearing down the frontend so their
        // button-lifting runs while it is still live.
        #if !os(tvOS)
        SecondControllerManager.shared.setInput(nil)
        #endif
        detachControllers()
        // Unwire both sinks BEFORE tearing down the core: pcsx_rearmed can emit a
        // final video frame during retro_unload_game / retro_deinit, and after
        // dlclose() any CGImage backed by core memory would crash on render.
        #if !os(tvOS)
        ExternalDisplayManager.shared.setRenderTarget(nil)
        externalRenderTarget = nil
        #endif
        frontend.videoSink = nil
        frontend.stop()
        rumbleOutput.stop()
        #if os(tvOS)
        displayRefreshRateMatcher.reset()
        #endif
        isRumbleActive = false
        flushBatteryFromSaveDir(pushesUnchanged: true)
    }

    /// The frontend writes the core's battery save (.srm) into `saveDir` on
    /// every pause and on stop, this hands it on to the store and the server.
    /// - Parameter pushesUnchanged: Also push a save the store already had. Done
    ///   on quit, so a push that failed earlier, offline for example, gets retried.
    private func flushBatteryFromSaveDir(pushesUnchanged: Bool) {
        guard isBatteryStaged, let battery = batteryFile.collect(), battery.isNew || pushesUnchanged else { return }
        cloudSync?.pushBattery(data: battery.data, isNew: battery.isNew)
    }

    // MARK: - Save state API (mirrors DeltaCoreSession)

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

    /// The slot most recently touched, by its content rather than just when it
    /// was last opened. The pause menu pre-selects this slot, and the
    /// Select-held quick save/load hotkeys act on it too, so a player never has
    /// to open the menu first to see which save is "active".
    var mostRecentSlot: Int {
        (0...20).compactMap { slot -> (slot: Int, date: Date)? in
            guard let date = stateModifiedAt(slot: slot) else { return nil }
            return (slot, date)
        }.max(by: { $0.date < $1.date })?.slot ?? 0
    }

    func saveState(slot: Int) throws {
        guard let data = frontend.saveStateData() else {
            throw LibretroFrontend.FrontendError.symbolMissing("retro_serialize")
        }
        try saveStates.backupSlotForUndoSave(romId: romId, slot: slot)
        try saveStates.writeState(romId: romId, slot: slot, data: data)
        let thumb = viewController.videoView.snapshot()?.pngData()
        if let thumb {
            try saveStates.writeThumbnail(romId: romId, slot: slot, data: thumb)
        }
        cloudSync?.pushState(slot: slot)
    }

    func loadState(slot: Int) throws {
        guard let data = try saveStates.readState(romId: romId, slot: slot) else { return }
        let snapshot = frontend.saveStateData()
        let thumb = viewController.videoView.snapshot()?.pngData()
        try apply(state: data, fallback: snapshot)
        if let snapshot {
            try saveStates.writeUndoLoadSnapshot(romId: romId, stateData: snapshot, thumbnailData: thumb)
        }
        pendingResumeSlot = nil
        switchPadToAnalogIfNeeded()
        // Discard audio queued before the jump so sound doesn't trail the picture.
        frontend.flushAudio()
    }

    func undoSave(slot: Int) throws {
        _ = try saveStates.restoreSlotFromUndoSave(romId: romId, slot: slot)
    }

    func undoLoad() throws {
        guard let data = try saveStates.readUndoLoadState(romId: romId) else { return }
        try apply(state: data, fallback: frontend.saveStateData())
        pendingResumeSlot = nil
        switchPadToAnalogIfNeeded()
        try saveStates.clearUndoLoad(romId: romId)
    }

    /// Goes back to `fallback` when the state's disc is not on this device.
    private func apply(state: Data, fallback: Data?) throws {
        guard frontend.loadStateData(state) else {
            throw LibretroFrontend.FrontendError.symbolMissing("retro_unserialize")
        }
        do {
            try discDrive?.insertDiscOfLoadedState()
        } catch {
            if let fallback { _ = frontend.loadStateData(fallback) }
            throw error
        }
    }

    // MARK: - Discs

    /// How long the tray stays open while the game runs. Games poll the lid and
    /// miss a change that is too short.
    private static let trayOpenSeconds = 1.0

    var hasSeveralDiscs: Bool { discDrive?.hasSeveralDiscs == true }
    var availableDiscs: [Int] { discDrive?.availableNumbers ?? [] }
    var currentDisc: Int? { discDrive?.currentNumber }

    /// Memory card and save states stay with the game that was started.
    func changeDisc(to number: Int) throws {
        guard let discDrive else { return }
        closeTrayTask?.cancel()
        try discDrive.change(to: number)
        // Rewinding past the change would put the old disc back in.
        rewindController?.discardHistory()
        closeTrayTask = Task { [weak self] in
            await self?.closeTrayAfterPlaying()
        }
    }

    private func closeTrayAfterPlaying() async {
        let step = 0.1
        var played = 0.0
        while played < Self.trayOpenSeconds {
            try? await Task.sleep(for: .seconds(step))
            guard !Task.isCancelled, !isStopped else { return }
            if !isPauseRequested { played += step }
        }
        discDrive?.closeTray()
    }

    var supportsReset: Bool { frontend.supportsReset }

    func reset() {
        pendingResumeSlot = nil
        frontend.reset()
        // Discard audio queued before the restart so sound doesn't trail the picture.
        frontend.flushAudio()
    }

    var isFastForwarding: Bool { frontend.isFastForwarding }

    @discardableResult
    func toggleFastForward() -> Bool {
        frontend.toggleFastForward()
    }

    // MARK: - Paths

    private func locateCoreDylib() throws -> String {
        guard let path = LibretroCoreLocator.path(for: core) else {
            throw LibretroFrontend.FrontendError.dylibNotFound(core.dylibName)
        }
        return path
    }

    private func libretroSystemDirectory() -> URL {
        documentsDirectory().appendingPathComponent("LibretroSystem", isDirectory: true)
    }

    private func libretroSaveDirectory() -> URL {
        documentsDirectory().appendingPathComponent("LibretroSaves", isDirectory: true)
    }

    private func documentsDirectory() -> URL {
        DefaultFileSystemService.documentsDirectory()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }
}

#if os(tvOS)
/// `GCEventViewController` is what actually suppresses a game controller's
/// B-to-system-`.menu`-press bridging (see `viewDidLoad`); a plain
/// `UIViewController` lets it through regardless of `pressesBegan`.
typealias LibretroGameViewControllerBase = GCEventViewController
#else
typealias LibretroGameViewControllerBase = UIViewController
#endif

final class LibretroGameViewController: LibretroGameViewControllerBase {
    private let core: LibretroCore
    private let aspectRatioPreference: PLibretroAspectRatioPreference
    private let screenPositionPreference: PEmulatorScreenPositionPreference
    let videoView = LibretroVideoView()
    #if !os(tvOS)
    let controllerView: LibretroTouchControllerView
    var onControlsHiddenChanged: ((Bool) -> Void)?
    private var controlsHidden = false
    #else
    /// Fired by a `.menu` press, be it the Siri Remote or a game controller's
    /// own Menu button: there is no touch overlay to tap on tvOS, so this is
    /// the only way into the pause menu.
    var onMenuPressed: (() -> Void)?
    #endif
    private let errorLabel = UILabel()
    private var aspectConstraint: NSLayoutConstraint?
    #if !os(tvOS)
    /// Top-anchor constraint used to slide the video within the safe area when
    /// custom placement is active. Its constant is recomputed each layout pass.
    private var verticalConstraint: NSLayoutConstraint?

    /// `verticalOffset` captured at the start of a drag, so the whole gesture is
    /// applied relative to it.
    private var basePanOffset: Double?

    /// Lets the user drag the game vertically. Only enabled while the touch
    /// controls are hidden (a physical controller is connected).
    private lazy var screenPanRecognizer: UIPanGestureRecognizer = {
        let r = UIPanGestureRecognizer(target: self, action: #selector(handleScreenPan(_:)))
        r.isEnabled = false
        return r
    }()

    init(
        controllerLayout: LibretroTouchControllerView.Layout,
        gameURL: URL,
        core: LibretroCore,
        aspectRatioPreference: PLibretroAspectRatioPreference,
        screenPositionPreference: PEmulatorScreenPositionPreference
    ) {
        self.core = core
        self.aspectRatioPreference = aspectRatioPreference
        self.screenPositionPreference = screenPositionPreference
        self.controllerView = LibretroTouchControllerView(layout: controllerLayout)
        super.init(nibName: nil, bundle: nil)
    }
    #else
    init(
        core: LibretroCore,
        aspectRatioPreference: PLibretroAspectRatioPreference,
        screenPositionPreference: PEmulatorScreenPositionPreference
    ) {
        self.core = core
        self.aspectRatioPreference = aspectRatioPreference
        self.screenPositionPreference = screenPositionPreference
        super.init(nibName: nil, bundle: nil)
    }
    #endif

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    private var displayRatio: CGFloat? {
        LibretroDisplayAspect.displayRatio(
            core: core, preference: aspectRatioPreference.psx, coreRatio: videoView.displayAspectRatio
        )
    }

    #if os(tvOS)
    /// Catches the Menu button, the Siri Remote and a game controller's own
    /// Menu button both deliver it as a `.menu` press. Not calling `super`
    /// keeps the system from treating it as "go back" / exiting the view,
    /// opening the pause menu instead.
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: Self.isMenuPress) else {
            return super.pressesBegan(presses, with: event)
        }
        onMenuPressed?()
    }

    /// The system acts on the end of a Menu press, letting it through would
    /// still dismiss a presented player.
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: Self.isMenuPress) else {
            return super.pressesEnded(presses, with: event)
        }
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard presses.contains(where: Self.isMenuPress) else {
            return super.pressesCancelled(presses, with: event)
        }
    }

    /// A keyboard's Escape counts as the remote's Menu button.
    ///
    /// Belt and suspenders alongside `controllerUserInteractionEnabled`:
    /// while a connected extended gamepad has its physical B held, a `.menu`
    /// press is the system's own B-to-menu bridging, not the Siri Remote, so
    /// it is ignored here too. The Siri Remote only ever exposes a
    /// microGamepad, never an extended one, so this never swallows its own
    /// Menu button.
    private static func isMenuPress(_ press: UIPress) -> Bool {
        guard press.type == .menu || press.key?.keyCode == .keyboardEscape else { return false }
        return !anyExtendedGamepadHasBHeld()
    }

    private static func anyExtendedGamepadHasBHeld() -> Bool {
        GCController.controllers().contains { $0.extendedGamepad?.buttonB.isPressed == true }
    }

    /// Presses only travel up from the focused view, so the player has to
    /// hold focus for the Menu press to reach it.
    override var preferredFocusEnvironments: [UIFocusEnvironment] { [videoView] }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setNeedsFocusUpdate()
        updateFocusIfNeeded()
    }

    /// Hands the pads and the remote back to UIKit before the player goes,
    /// see `TVGameControllerEventViewController.viewWillDisappear`.
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        controllerUserInteractionEnabled = true
    }
    #endif

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        #if os(tvOS)
        // Belongs to GCEventViewController: NO is the default, but set it
        // explicitly to document intent. Without it, a connected game
        // controller's B button also arrives as a system `.menu` press,
        // which would pause the game on every ordinary B press. L1+R1 is the
        // dedicated shortcut instead (see `LibretroControllerInput`); the
        // Siri Remote's own Menu button and a keyboard's Escape are
        // unaffected, they never go through this flag.
        controllerUserInteractionEnabled = false
        #endif

        #if !os(tvOS)
        // Re-apply placement + control visibility when a physical controller
        // connects/disconnects, live during a session.
        var connectionNames: [NSNotification.Name] = [.GCControllerDidConnect, .GCControllerDidDisconnect]
        #if DEBUG
        connectionNames.append(.emulatorSimulatedControllerChanged)
        #endif
        for name in connectionNames {
            NotificationCenter.default.addObserver(
                self, selector: #selector(controllerConnectionChanged), name: name, object: nil
            )
        }
        #endif

        videoView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(videoView)
        videoView.onDisplayAspectRatioChange = { [weak self] in self?.applyAspectConstraints() }
        applyAspectConstraints()

        #if !os(tvOS)
        view.addGestureRecognizer(screenPanRecognizer)

        controllerView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controllerView)
        NSLayoutConstraint.activate([
            controllerView.topAnchor.constraint(equalTo: view.topAnchor),
            controllerView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            controllerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controllerView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        updateControlsVisibility()
        #endif

        errorLabel.numberOfLines = 0
        errorLabel.textColor = .systemRed
        errorLabel.textAlignment = .center
        errorLabel.font = .systemFont(ofSize: 14, weight: .medium)
        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        errorLabel.isHidden = true
        view.addSubview(errorLabel)
        NSLayoutConstraint.activate([
            errorLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            errorLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            errorLabel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 16),
            errorLabel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -16)
        ])
    }

    func showError(_ message: String) {
        errorLabel.text = message
        errorLabel.isHidden = false
    }

    #if !os(tvOS)
    override func viewWillTransition(
        to size: CGSize,
        with coordinator: UIViewControllerTransitionCoordinator
    ) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { [weak self] _ in
            self?.controllerView.setNeedsLayout()
            self?.controllerView.layoutIfNeeded()
            // Portrait/landscape flips whether custom placement applies.
            self?.applyAspectConstraints()
        })
    }
    #endif

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Pick up changes made from settings while paused in the menu overlay.
        applyAspectConstraints()
        #if !os(tvOS)
        updateControlsVisibility()
        #endif
    }

    #if !os(tvOS)
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateVerticalOffsetConstant()
    }

    @objc private func controllerConnectionChanged() {
        applyAspectConstraints()
        updateControlsVisibility()
    }

    /// Hide the touch overlay when a physical controller is connected; a
    /// standalone menu button (SwiftUI) then provides access to the in-game
    /// menu, and the game becomes draggable.
    private func updateControlsVisibility() {
        let hide = EmulatorControllerState.isConnected
        controllerView.isHidden = hide
        screenPanRecognizer.isEnabled = hide
        if hide != controlsHidden {
            controlsHidden = hide
            onControlsHiddenChanged?(hide)
        }
        updatePhoneVideoVisibility()
    }

    /// Hides the phone's own game picture once the TV already carries it and
    /// phone-controller-only mode is on, so the touch controls get the full
    /// screen. Safe to hide: the external picture is painted through a separate
    /// mirror layer (`LibretroExternalRenderTarget`), not through this view, so
    /// `isHidden` here has no effect on the TV feed.
    func updatePhoneVideoVisibility() {
        videoView.isHidden = ExternalDisplayManager.shared.isPhoneVideoHidden(areTouchControlsHidden: controlsHidden)
    }
    #endif

    deinit {
        NotificationCenter.default.removeObserver(self)
        #if os(tvOS)
        os.Logger(subsystem: Bundle.main.bundleIdentifier ?? "romm", category: "PadInput")
            .info("game view controller released")
        #endif
    }

    #if !os(tvOS)
    /// Re-installs the aspect constraint for `videoView`: the PlayStation
    /// preference, else the core's own shape (see `LibretroDisplayAspect`).
    func applyAspectConstraints() {
        aspectConstraint?.isActive = false
        aspectConstraint = nil
        verticalConstraint = nil

        // Common constraints — center + don't exceed view bounds, prefer to fill.
        // We rebuild from scratch to keep this idempotent across pref changes.
        view.constraints
            .filter { ($0.firstItem as? UIView) === videoView || ($0.secondItem as? UIView) === videoView }
            .forEach { view.removeConstraint($0) }

        let widthLimit = videoView.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor)
        let widthFill = videoView.widthAnchor.constraint(equalTo: view.widthAnchor)
        widthFill.priority = .defaultHigh

        // Controller Mode: when active (see `isCustomPlacementActive`) the video
        // is limited to a user-chosen fraction of the safe-area height and slid
        // vertically via a top-anchor constant (recomputed in layout, because
        // the actual height depends on the aspect ratio). Otherwise it fills the
        // whole view and centers, as before.
        let vertical: NSLayoutConstraint
        let heightLimit: NSLayoutConstraint
        let heightFill: NSLayoutConstraint
        if isCustomPlacementActive {
            let fraction = CGFloat(min(1.0, max(0.3, screenPositionPreference.heightFraction)))
            let guide = view.safeAreaLayoutGuide
            let top = videoView.topAnchor.constraint(equalTo: guide.topAnchor, constant: 0)
            verticalConstraint = top
            vertical = top
            heightLimit = videoView.heightAnchor.constraint(lessThanOrEqualTo: guide.heightAnchor, multiplier: fraction)
            heightFill = videoView.heightAnchor.constraint(equalTo: guide.heightAnchor, multiplier: fraction)
            heightFill.priority = .defaultHigh
        } else {
            vertical = videoView.centerYAnchor.constraint(equalTo: view.centerYAnchor)
            heightLimit = videoView.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor)
            heightFill = videoView.heightAnchor.constraint(equalTo: view.heightAnchor)
            heightFill.priority = .defaultHigh
        }

        NSLayoutConstraint.activate([
            videoView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            vertical,
            widthLimit, heightLimit, widthFill, heightFill
        ])

        if let ratio = displayRatio {
            let c = videoView.widthAnchor.constraint(equalTo: videoView.heightAnchor, multiplier: ratio)
            c.isActive = true
            aspectConstraint = c
        }

        view.layoutIfNeeded()
        updateVerticalOffsetConstant()
    }

    /// Whether the user's custom vertical placement should apply right now: only
    /// while a physical controller is connected, portrait only (in landscape the
    /// game already fills the height).
    private var isCustomPlacementActive: Bool {
        guard view.bounds.height >= view.bounds.width else { return false }
        return EmulatorControllerState.isConnected
    }

    /// Drag-to-move handler: converts the vertical pan into a `verticalOffset`
    /// (0…1) relative to where the drag started, then slides the video live.
    @objc private func handleScreenPan(_ gesture: UIPanGestureRecognizer) {
        guard isCustomPlacementActive else { return }
        switch gesture.state {
        case .began:
            basePanOffset = screenPositionPreference.verticalOffset
        case .changed:
            let free = max(1, view.safeAreaLayoutGuide.layoutFrame.height - videoView.frame.height)
            let base = basePanOffset ?? screenPositionPreference.verticalOffset
            let delta = Double(gesture.translation(in: view).y / free)
            screenPositionPreference.verticalOffset = min(1.0, max(0.0, base + delta))
            updateVerticalOffsetConstant()
            view.layoutIfNeeded()
        case .ended, .cancelled, .failed:
            basePanOffset = nil
        default:
            break
        }
    }

    /// Slides the video within the safe area to the user's vertical offset.
    /// `0` = flush top, `0.5` = centered, `1` = flush bottom. Runs from
    /// `viewDidLayoutSubviews` because it needs the resolved video height.
    private func updateVerticalOffsetConstant() {
        guard let top = verticalConstraint else { return }
        let guideHeight = view.safeAreaLayoutGuide.layoutFrame.height
        let videoHeight = videoView.frame.height
        let free = max(0, guideHeight - videoHeight)
        let offset = CGFloat(min(1.0, max(0.0, screenPositionPreference.verticalOffset)))
        let target = (offset * free).rounded()
        if abs(target - top.constant) > 0.5 {
            top.constant = target
        }
    }
    #else
    /// No touch overlay to carve space for and no drag-to-move on tvOS: the
    /// video always fills the screen, centered, in the picture's shape.
    func applyAspectConstraints() {
        aspectConstraint?.isActive = false
        aspectConstraint = nil

        view.constraints
            .filter { ($0.firstItem as? UIView) === videoView || ($0.secondItem as? UIView) === videoView }
            .forEach { view.removeConstraint($0) }

        let widthLimit = videoView.widthAnchor.constraint(lessThanOrEqualTo: view.widthAnchor)
        let widthFill = videoView.widthAnchor.constraint(equalTo: view.widthAnchor)
        widthFill.priority = .defaultHigh
        let heightLimit = videoView.heightAnchor.constraint(lessThanOrEqualTo: view.heightAnchor)
        let heightFill = videoView.heightAnchor.constraint(equalTo: view.heightAnchor)
        heightFill.priority = .defaultHigh

        NSLayoutConstraint.activate([
            videoView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            videoView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            widthLimit, heightLimit, widthFill, heightFill
        ])

        if let ratio = displayRatio {
            let c = videoView.widthAnchor.constraint(equalTo: videoView.heightAnchor, multiplier: ratio)
            c.isActive = true
            aspectConstraint = c
        }

        view.layoutIfNeeded()
    }
    #endif
}

#if !os(tvOS)
// MARK: - Second player over the network
// Phone as Controller pairs an iPhone to a TV session; tvOS has no iPhone to
// pair with itself, so this whole mechanism is iOS-only.

extension LibretroSession: PSecondPlayerInput {

    func setSecondPlayerConnected(_ connected: Bool) {
        hasRemotePad = connected
        if !connected { frontend.clearAllButtons(player: Self.remotePadPlayer) }
        updateSecondPlayerPort()
    }

    func setSecondPlayerButton(_ button: RemoteGamepadButton, pressed: Bool) {
        frontend.setButton(button.libretroButton, pressed: pressed, player: Self.remotePadPlayer)
    }
}
#endif

// MARK: - Controller hotkeys

extension LibretroSession: PControllerHotkeyActions {
    func quickSave() {
        do {
            try saveState(slot: mostRecentSlot)
            onHotkeyFeedback?(.saved)
        } catch {
            print("[Libretro] quick save failed: \(error.localizedDescription)")
        }
    }

    func quickLoad() {
        // `loadState` silently no-ops on an empty slot instead of throwing, so
        // check first: otherwise a Select+L1 on a fresh game would still flash
        // "Loaded" for a load that never happened.
        guard hasState(slot: mostRecentSlot) else { return }
        do {
            try loadState(slot: mostRecentSlot)
            onHotkeyFeedback?(.loaded)
        } catch {
            print("[Libretro] quick load failed: \(error.localizedDescription)")
        }
    }

    func setFastForwarding(_ active: Bool) {
        frontend.setFastForwarding(active)
        if active {
            onHotkeyFeedback?(.fastForwardStarted)
        }
    }
}
