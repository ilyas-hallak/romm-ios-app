import Foundation
import Observation

/// Shows one streamed game: turns what the session and the player report into
/// a picture, a menu or a dialog. The coordinator owns the session, so leaving
/// always goes through it.
@MainActor
@Observable
final class TVStreamViewModel {
    enum Screen: Equatable {
        case playing
        case dialog(TVStreamDialog)
        case closed
    }

    enum Menu {
        case main, settings
    }

    typealias MakePlayer = @MainActor (
        StreamRoom, StreamQuality, StreamFrameRate, _ onEvent: @escaping @Sendable (StreamPlayerEvent) -> Void
    ) -> PStreamPlayer?

    /// About a minute each, the server gives up on a save after a few.
    private static let maximumSavingRounds = 4
    private static let maximumReconnects = 30
    /// A stream that never worked will hardly start to.
    private static let maximumFirstConnects = 5
    /// The server refuses a second connection within half a second.
    private static let reconnectPause = Duration.seconds(1)
    /// How long a look at the home screen keeps the game running.
    private static let backgroundGrace = 10.0
    /// Background time kept back for telling the server.
    private static let releaseReserve = 10.0

    let game: TVStreamGame
    private(set) var screen = Screen.dialog(.reserving) {
        didSet { updatePad() }
    }
    private(set) var menu: Menu? {
        didSet {
            updatePad()
            if (menu == nil) != (oldValue == nil) { log?.note(menu == nil ? "menu closed" : "menu opened") }
        }
    }
    private(set) var statistics = StreamStatistics()
    private(set) var pad: ConnectedPad?
    /// Stays on through a reconnect, the hint belongs to the start only.
    private(set) var hasStartedPlaying = false
    private(set) var quality: StreamQuality
    private(set) var frameRate: StreamFrameRate
    private(set) var selectButton = SelectButton.standard
    private(set) var showsControlsHint: Bool
    private(set) var showsStatistics: Bool

    /// Asked for by the pad, the Siri Remote moves the focus by itself.
    @ObservationIgnored var onMenuCommand: ((EmulatorMenuCommand) -> Void)? {
        didSet { padInput.onMenuCommand = onMenuCommand }
    }

    @ObservationIgnored private let coordinator: PStreamingSessionCoordinator
    @ObservationIgnored private let preferences: PStreamingPreferences
    @ObservationIgnored private let selectButtonPreference: PSelectButtonPreference
    @ObservationIgnored private let controlsHintPreference: PControlsHintPreference
    @ObservationIgnored private let padInput: PTVStreamPad
    @ObservationIgnored private let display: PDisplayCriteriaMatching
    @ObservationIgnored private let audioSession: PStreamAudioSession
    @ObservationIgnored private let backgroundTime: PBackgroundTime
    @ObservationIgnored private let log: PStreamLog?
    @ObservationIgnored private let makePlayer: MakePlayer
    @ObservationIgnored private let sleep: @Sendable (Duration) async throws -> Void

    @ObservationIgnored private var hasBegun = false
    /// False before the session began and after it is over. The coordinator
    /// outlives this screen and can still tell about the one before.
    @ObservationIgnored private var followsSession = false
    @ObservationIgnored private var isLeaving = false
    @ObservationIgnored private var isInBackground = false
    @ObservationIgnored private var room: StreamRoom?
    @ObservationIgnored private var player: PStreamPlayer?
    @ObservationIgnored private var requested: (quality: StreamQuality, frameRate: StreamFrameRate)?
    @ObservationIgnored private var hasConnected = false
    @ObservationIgnored private var reconnects = 0
    @ObservationIgnored private var savingRounds = 0
    @ObservationIgnored private var beginTask: Task<Void, Never>?
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?
    @ObservationIgnored private var statisticsTask: Task<Void, Never>?
    @ObservationIgnored private var graceTask: Task<Void, Never>?
    @ObservationIgnored private var leaveTask: Task<Void, Never>?

    init(
        game: TVStreamGame,
        coordinator: PStreamingSessionCoordinator,
        preferences: PStreamingPreferences,
        selectButtonPreference: PSelectButtonPreference,
        controlsHintPreference: PControlsHintPreference,
        pad: PTVStreamPad,
        display: PDisplayCriteriaMatching,
        audioSession: PStreamAudioSession,
        backgroundTime: PBackgroundTime,
        log: PStreamLog? = nil,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        makePlayer: @escaping MakePlayer
    ) {
        self.game = game
        self.coordinator = coordinator
        self.preferences = preferences
        self.selectButtonPreference = selectButtonPreference
        self.controlsHintPreference = controlsHintPreference
        self.padInput = pad
        self.display = display
        self.audioSession = audioSession
        self.backgroundTime = backgroundTime
        self.log = log
        self.sleep = sleep
        self.makePlayer = makePlayer
        quality = preferences.quality
        frameRate = preferences.frameRate(forRomId: game.romId) ?? game.expectedFrameRate
        showsControlsHint = controlsHintPreference.isEnabled
        showsStatistics = preferences.showsStatistics
    }

    func start() {
        guard !hasBegun else { return }
        hasBegun = true
        padInput.onMenuRequested = { [weak self] in self?.toggleMenu() }
        readPad()
        updatePad()
        statisticsTask = Task { [weak self, sleep] in
            while (try? await sleep(.seconds(1))) != nil, let self { self.readStatistics() }
        }
        followSession()
        beginGame()
    }

    // MARK: - Session

    private func beginGame(memoryCard: MemoryCardDecision? = nil, showing dialog: TVStreamDialog = .reserving) {
        begin(showing: dialog) { [game] in $0.start(romId: game.romId, memoryCard: memoryCard) }
    }

    private func begin(showing dialog: TVStreamDialog, _ step: @escaping (PStreamingSessionCoordinator) -> Bool) {
        room = nil
        hasConnected = false
        reconnects = 0
        screen = .dialog(dialog)
        guard !step(coordinator) else { return followsSession = true }
        // The game before is still being given back.
        followsSession = false
        screen = .dialog(.savingPreviousGame)
        beginTask = Task {
            await coordinator.end(saving: true)
            guard !Task.isCancelled else { return }
            beginTask = nil
            if step(coordinator) { followsSession = true } else { screen = .dialog(.failed(.unreachable)) }
        }
    }

    /// Calls `sessionChanged` after every change, for as long as this exists.
    private func followSession() {
        withObservationTracking {
            _ = coordinator.state
        } onChange: { [weak self] in
            Task { @MainActor in
                // First, so no change in between is missed.
                self?.followSession()
                self?.sessionChanged()
            }
        }
    }

    private func sessionChanged() {
        guard followsSession else { return }
        switch coordinator.state {
        case .idle, .releasing: break
        case .reserving where savingRounds > 0: break
        case .reserving: screen = .dialog(.reserving)
        case .savingPreviousGame: screen = .dialog(.savingPreviousGame)
        case .launching(let isUnpacking): screen = .dialog(isUnpacking ? .unpacking : .starting)
        case .ready(let room):
            guard self.room != room else { return }
            self.room = room
            savingRounds = 0
            screen = .dialog(.connecting)
            connect()
        case .ended(_, let reason): sessionIsOver(.ended(reason: reason))
        // Nobody can ask how long a save still takes, so this only waits on.
        case .failed(.savingPreviousGame) where savingRounds < Self.maximumSavingRounds:
            savingRounds += 1
            beginGame(showing: .savingPreviousGame)
        case .failed(let error): sessionIsOver(.failed(error))
        }
    }

    private func sessionIsOver(_ dialog: TVStreamDialog) {
        followsSession = false
        savingRounds = 0
        stopStream()
        screen = .dialog(dialog)
        Task { await audioSession.giveBack() }
    }

    /// Gives the server back, then shows `dialog` or closes.
    private func leave(showing dialog: TVStreamDialog? = nil) {
        guard !isLeaving else { return }
        isLeaving = true
        followsSession = false
        savingRounds = 0
        beginTask?.cancel()
        beginTask = nil
        stopStream()
        screen = .dialog(.closing)
        leaveTask = Task {
            await coordinator.end(saving: true)
            await audioSession.giveBack()
            isLeaving = false
            switch coordinator.state {
            case .failed(.notReleased): screen = .dialog(.failed(.notReleased))
            case .failed(.alreadyPlaying(let running)): screen = .dialog(.stillRunning(running))
            default: dialog.map { screen = .dialog($0) } ?? close()
            }
        }
    }

    private func close() {
        stopStream()
        statisticsTask?.cancel()
        padInput.detach()
        screen = .closed
    }

    /// The screen went away without being closed, for example with the account.
    func dismissed() {
        guard screen != .closed else { return }
        followsSession = false
        beginTask?.cancel()
        close()
        Task { [coordinator, audioSession] in
            await coordinator.end(saving: true)
            await audioSession.giveBack()
        }
    }

    // MARK: - Stream

    private func connect() {
        // Coming back to the app connects.
        guard !isInBackground, let room else { return }
        let player = makePlayer(room, quality, frameRate) { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        guard let player else { return leave(showing: .failed(.invalidRoomAddress)) }
        self.player = player
        requested = (quality, frameRate)
        log?.note("connecting, \(quality.height)p at \(frameRate.rawValue)")
        display.requestedRefreshRate = Double(frameRate.rawValue)
        player.start()
    }

    private func disconnect() {
        reconnectTask?.cancel()
        menu = nil
        // Before the connection closes, so the game sees every button released.
        padInput.disconnect()
        player?.stop()
        player = nil
    }

    private func stopStream() {
        disconnect()
        room = nil
        display.requestedRefreshRate = nil
    }

    private func handle(_ event: StreamPlayerEvent) {
        guard let player, event.playerID == player.id else { return }
        switch event.kind {
        case .connected:
            hasConnected = true
            hasStartedPlaying = true
            screen = .playing
            padInput.connect { [weak player] in player?.send($0) }
        case .closed(let closure):
            log?.note("closed: \(closure)")
            disconnect()
            streamClosed(closure)
        }
    }

    private func streamClosed(_ closure: StreamClosure) {
        let dialog = TVStreamDialog.closed(closure, wasConnected: hasConnected)
        switch closure {
        case .requested: break
        case .connectionLost:
            guard reconnects < (hasConnected ? Self.maximumReconnects : Self.maximumFirstConnects) else {
                return leave(showing: dialog)
            }
            reconnects += 1
            reconnect(showing: hasConnected ? .reconnecting : .connecting)
        // The game goes on, maybe on another device, so the player decides.
        case .endedByServer, .noPicture, .localNetworkDenied: screen = .dialog(dialog)
        case .rejected, .untrustedCertificate, .unencrypted: leave(showing: dialog)
        }
    }

    private func reconnect(showing dialog: TVStreamDialog) {
        screen = .dialog(dialog)
        reconnectTask = Task {
            try? await sleep(Self.reconnectPause)
            if !Task.isCancelled, player == nil { connect() }
        }
    }

    private func readStatistics() {
        guard let player, screen == .playing else { return }
        statistics = player.takeStatistics()
        if statistics.shownFramesPerSecond > 0 { reconnects = 0 }
        log?.append(statistics.logLine)
    }

    // MARK: - Background

    /// The server cannot pause a game. So it ends after a short while, which
    /// also frees the only seat most servers have.
    func setInBackground(_ isInBackground: Bool) {
        guard self.isInBackground != isInBackground, screen != .closed else { return }
        self.isInBackground = isInBackground
        log?.note(isInBackground ? "left the app" : "back in the app")
        if isInBackground { enterBackground() } else { returnToForeground() }
    }

    private func enterBackground() {
        display.requestedRefreshRate = nil
        if player != nil {
            disconnect()
            screen = .dialog(hasConnected ? .reconnecting : .connecting)
        }
        guard isLeaving || followsSession || beginTask != nil else { return }
        backgroundTime.begin()
        graceTask = Task {
            if !isLeaving {
                let grace = min(Self.backgroundGrace, max(0, backgroundTime.remaining - Self.releaseReserve))
                try? await sleep(.seconds(grace))
                guard !Task.isCancelled else { return }
                // The session can be over by now, and says so itself.
                if followsSession || beginTask != nil { leave(showing: .leftApp) }
            }
            await leaveTask?.value
            backgroundTime.end()
        }
    }

    private func returnToForeground() {
        // Once it began, giving the server back goes on.
        if !isLeaving {
            graceTask?.cancel()
            backgroundTime.end()
        }
        graceTask = nil
        if case .dialog(let dialog) = screen, dialog.isBusy, player == nil { connect() }
    }

    // MARK: - Controller and menu

    func readPad() {
        padInput.reload()
        pad = padInput.connected
        selectButton = .resolved(chosen: selectButtonPreference.chosen, hasTouchpad: pad?.hasTouchpad ?? false)
    }

    func makeControlsHint() -> ControlsHint? {
        showsControlsHint ? padInput.makeControlsHint() : nil
    }

    private func updatePad() {
        let navigates = menu != nil || screen != .playing
        if padInput.isNavigatingMenu != navigates { padInput.isNavigatingMenu = navigates }
    }

    private func toggleMenu() {
        guard screen == .playing else { return }
        if menu == nil { menu = .main } else { resume() }
    }

    /// The Menu button of the Siri Remote.
    func exitPressed() {
        switch screen {
        case .playing where menu == nil: menu = .main
        case .dialog(let dialog) where dialog.isBusy: dialog.choices.first.map(choose)
        default: goBack()
        }
    }

    /// Never cancels a start, that is too easy to hit while waiting.
    func goBack() {
        switch screen {
        case .playing: if menu == .settings { menu = .main } else if menu == .main { resume() }
        case .dialog(let dialog): if dialog.choices.contains(.close) { choose(.close) }
        case .closed: break
        }
    }

    private func resume() {
        menu = nil
        guard let requested, requested != (quality, frameRate) else { return }
        disconnect()
        reconnect(showing: .changingPicture)
    }

    /// What can hold the focus right now, in order.
    var focusItems: [TVStreamFocus] {
        switch (screen, menu) {
        case (.dialog(let dialog), _): dialog.choices.map(TVStreamFocus.choice)
        case (.playing, .main): tiles.map(TVStreamFocus.tile)
        case (.playing, .settings): settings.map(TVStreamFocus.setting) + [.closeSettings]
        case (.playing, nil), (.closed, _): []
        }
    }

    var tiles: [TVStreamMenuTile] {
        game.hasAnalogButton ? [.resume, .settings, .analog, .quit] : [.resume, .settings, .quit]
    }

    var settings: [TVStreamSetting] {
        [.quality, .frameRate] + (pad?.hasTouchpad == true ? [.selectButton] : []) + [.controlsHint, .statistics]
    }

    func activate(_ item: TVStreamFocus) {
        switch item {
        case .choice(let choice): choose(choice)
        case .tile(.resume): resume()
        case .tile(.settings): menu = .settings
        case .tile(.analog):
            resume()
            padInput.pressAnalogButton()
        case .tile(.quit): leave()
        case .setting(let setting): step(setting, by: 1)
        case .closeSettings: menu = .main
        }
    }

    func step(_ setting: TVStreamSetting, by delta: Int) {
        switch setting {
        case .quality:
            quality = quality.stepped(by: delta)
            preferences.quality = quality
        case .frameRate:
            frameRate = frameRate.other
            preferences.setFrameRate(frameRate, forRomId: game.romId)
        case .selectButton:
            selectButtonPreference.chosen = selectButton == .standard ? .touchpad : .standard
            readPad()
        case .controlsHint:
            showsControlsHint.toggle()
            controlsHintPreference.isEnabled = showsControlsHint
        case .statistics:
            showsStatistics.toggle()
            preferences.showsStatistics = showsStatistics
        }
    }

    /// tvOS only switches the TV to 50 Hz when the player allowed it.
    var needsFrameRateMatching: Bool {
        frameRate == .fifty && !display.isDisplayCriteriaMatchingEnabled
    }

    private func choose(_ choice: TVStreamDialog.Choice) {
        guard case .dialog(let dialog) = screen, dialog.choices.contains(choice) else { return }
        switch choice {
        case .continuePlaying:
            guard let running = dialog.running else { return }
            begin(showing: .starting) { $0.continuePlaying(running) }
        case .replaceRunning:
            guard let running = dialog.running else { return }
            begin(showing: .savingPreviousGame) { [game] in $0.replace(running, withRomId: game.romId) }
        case .endRunning:
            guard let running = dialog.running else { return }
            // Taken over first, only a session of its own can be ended.
            coordinator.continuePlaying(running)
            leave()
        case .keepMemoryCard: beginGame(memoryCard: .keep)
        case .startFresh: beginGame(memoryCard: .startFresh)
        case .tryAgain: beginGame()
        case .reconnect:
            reconnects = 0
            reconnect(showing: .connecting)
        case .cancel, .saveAndQuit, .releaseAgain: leave()
        case .close:
            close()
            // A start without a clear answer may have reserved the server.
            Task { [coordinator] in await coordinator.end(saving: true) }
        }
    }
}
