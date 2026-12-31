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

        var isBusy: Bool { if case .dialog(let dialog) = self { dialog.isBusy } else { false } }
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
    /// Somebody who still taps the buttons of the game must not quit it when
    /// the connection drops.
    private static let accidentalPressTime = Duration.seconds(2)
    /// Giving a game back takes seconds, unless the streaming server is gone.
    private static let returnLimit = Duration.seconds(30)
    /// Background time kept back for telling the server.
    private static let releaseReserve = 10.0

    let game: TVStreamGame
    private(set) var screen = Screen.dialog(.reserving) {
        didSet {
            updatePad()
            if screen.isBusy, !oldValue.isBusy { ignoreAccidentalPresses() }
        }
    }
    /// The game that was already running, when that is not `game`.
    private var continued: RunningStream?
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
    /// Opening a game that was running already, maybe on another device.
    @ObservationIgnored private var isContinuing = false
    @ObservationIgnored private var acceptsBusyChoice = false
    @ObservationIgnored private var pressesAnalogOnceConnected = false
    @ObservationIgnored private var isInBackground = false
    @ObservationIgnored private var room: StreamRoom?
    @ObservationIgnored private var player: PStreamPlayer?
    /// Fixed for a session. After a change in a running one some games
    /// hardly sent a new picture.
    private var sessionQuality: StreamQuality
    @ObservationIgnored private var requestedFrameRate: StreamFrameRate?
    @ObservationIgnored private var hasConnected = false
    @ObservationIgnored private var reconnects = 0
    @ObservationIgnored private var savingRounds = 0
    @ObservationIgnored private var busyChoiceTask: Task<Void, Never>?
    @ObservationIgnored private var beginTask: Task<Void, Never>?
    @ObservationIgnored private var returnLimitTask: Task<Void, Never>?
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
        sessionQuality = preferences.quality
        frameRate = game.expectedFrameRate
        showsControlsHint = controlsHintPreference.isEnabled
        showsStatistics = preferences.showsStatistics
    }

    func start() {
        guard !hasBegun else { return }
        hasBegun = true
        padInput.onMenuRequested = { [weak self] in self?.toggleMenu() }
        readPad()
        updatePad()
        ignoreAccidentalPresses()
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

    private func begin(
        showing dialog: TVStreamDialog, continuing running: RunningStream? = nil, _ step: @escaping (PStreamingSessionCoordinator) -> Bool
    ) {
        room = nil
        isContinuing = running != nil
        continued = running.flatMap { isOpenedGame($0) ? nil : $0 }
        frameRate = startFrameRate
        sessionQuality = quality
        hasConnected = false
        reconnects = 0
        screen = .dialog(dialog)
        guard !step(coordinator) else { return followsSession = true }
        // The game before is still being given back.
        followsSession = false
        screen = .dialog(.savingPreviousGame)
        returnLimitTask = Task {
            try? await sleep(Self.returnLimit)
            guard !Task.isCancelled else { return }
            let reason = await coordinator.reasonForSilence()
            guard !Task.isCancelled else { return }
            stopWaiting()
            screen = .dialog(.failed(reason))
        }
        beginTask = Task {
            await coordinator.end(saving: true)
            guard !Task.isCancelled else { return }
            returnLimitTask?.cancel()
            beginTask = nil
            if step(coordinator) { followsSession = true } else { screen = .dialog(.failed(.unreachable)) }
        }
    }

    /// For the game before to be given back.
    private func stopWaiting() {
        beginTask?.cancel()
        beginTask = nil
        returnLimitTask?.cancel()
    }

    private func isOpenedGame(_ running: RunningStream) -> Bool {
        running.romName == game.name && running.session.platform.lowercased() == game.platformSlug?.lowercased()
    }

    private var startFrameRate: StreamFrameRate {
        if let continued {
            return .expected(platform: continued.session.platform, regions: [], fileName: continued.romName ?? "")
        }
        return preferences.frameRate(forRomId: game.romId) ?? game.expectedFrameRate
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
        case .ended(_, let reason): sessionIsOver(offeringAgain(.ended(reason: reason)))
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

    /// Again would start the opened game, not the one that was just played.
    private func offeringAgain(_ dialog: TVStreamDialog) -> TVStreamDialog {
        guard continued != nil else { return dialog }
        var dialog = dialog
        dialog.choices.removeAll { $0 == .streamAgain }
        return dialog
    }

    /// Closes without ending the game, which can go on on another device.
    private func leaveRunning() {
        followsSession = false
        stopWaiting()
        coordinator.leaveRunning()
        close()
        Task { [audioSession] in await audioSession.giveBack() }
    }

    private var mayRunElsewhere: Bool { isPlayedElsewhere || (isContinuing && room == nil) }

    /// Gives the server back, then shows `dialog` or closes.
    private func leave(showing dialog: TVStreamDialog? = nil) {
        guard !isLeaving else { return }
        isLeaving = true
        followsSession = false
        savingRounds = 0
        stopWaiting()
        stopStream()
        screen = .dialog(.closing)
        returnLimitTask = Task {
            try? await sleep(Self.returnLimit)
            if !Task.isCancelled { screen = .dialog(.closingSlowly) }
        }
        leaveTask = Task {
            await coordinator.end(saving: true)
            returnLimitTask?.cancel()
            // Once closed, the sound is given back already.
            if screen != .closed { await audioSession.giveBack() }
            isLeaving = false
            guard screen != .closed else { return }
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
        busyChoiceTask?.cancel()
        padInput.detach()
        screen = .closed
    }

    /// The screen went away without being closed, for example with the account.
    func dismissed() {
        guard screen != .closed else { return }
        if mayRunElsewhere, followsSession { return leaveRunning() }
        closeNow()
    }

    /// Closes at once, the server is told meanwhile. One that does not answer
    /// must not hold up a player who has nothing to lose.
    private func closeNow() {
        followsSession = false
        savingRounds = 0
        graceTask?.cancel()
        stopWaiting()
        close()
        backgroundTime.begin()
        // Not after the server answered, another game can use the sound by then.
        Task { [audioSession] in await audioSession.giveBack() }
        Task { [coordinator, backgroundTime] in
            await coordinator.end(saving: true)
            backgroundTime.end()
        }
    }

    // MARK: - Stream

    private func connect() {
        // Coming back to the app connects.
        guard !isInBackground, let room else { return }
        let player = makePlayer(room, sessionQuality, frameRate) { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        guard let player else { return leave(showing: .failed(.invalidRoomAddress)) }
        self.player = player
        requestedFrameRate = frameRate
        log?.note("connecting, \(sessionQuality.height)p at \(frameRate.rawValue)")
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
            if pressesAnalogOnceConnected { padInput.pressAnalogButton() }
            pressesAnalogOnceConnected = false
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

    private var isPlayedElsewhere: Bool { screen == .dialog(.closed(.endedByServer, wasConnected: hasConnected)) }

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
        // Ending it would take the game from the device it was opened on.
        guard !isPlayedElsewhere else { return }
        backgroundTime.begin()
        graceTask = Task {
            guard isLeaving || followsSession || beginTask != nil else {
                // A failed start can still reserve the server.
                await coordinator.end(saving: true)
                if !Task.isCancelled { backgroundTime.end() }
                return
            }
            if !isLeaving {
                let grace = min(Self.backgroundGrace, max(0, backgroundTime.remaining - Self.releaseReserve))
                try? await sleep(.seconds(grace))
                guard !Task.isCancelled else { return }
                // The session can be over by now, and says so itself.
                if mayRunElsewhere, followsSession {
                    leaveRunning()
                } else if followsSession || beginTask != nil {
                    leave(showing: offeringAgain(.leftApp))
                } else {
                    // The start failed meanwhile and can still reserve the server.
                    await coordinator.end(saving: true)
                }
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
        case .dialog(let dialog):
            let ways: [TVStreamDialog.Choice] = [.close, .leaveRunning] + (dialog.isBusy ? [] : [.cancel])
            if let choice = ways.first(where: dialog.choices.contains) { choose(choice) }
        case .closed: break
        }
    }

    private func resume() {
        menu = nil
        guard let requestedFrameRate, requestedFrameRate != frameRate else { return }
        disconnect()
        reconnect(showing: .changingFrameRate)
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

    /// Where the focus goes once `items` are on screen. A new dialog starts at its
    /// first choice, even when the one before had the focused choice as well.
    func focus(after current: TVStreamFocus?, in items: [TVStreamFocus]) -> TVStreamFocus? {
        if case .dialog = screen { return items.first }
        guard let current, items.contains(current) else { return items.first }
        return current
    }

    var title: String { continued.map { $0.romName ?? "Unknown Game" } ?? game.name }
    var coverURL: URL? { continued == nil ? game.coverURL : nil }

    var tiles: [TVStreamMenuTile] {
        TVStreamGame.hasAnalogButton(platformSlug: continued?.session.platform ?? game.platformSlug) ? [.resume, .settings, .analog, .quit] : [.resume, .settings, .quit]
    }

    var settings: [TVStreamSetting] {
        [.quality, .frameRate] + (pad?.hasTouchpad == true ? [.selectButton] : []) + [.controlsHint, .statistics]
    }

    func activate(_ item: TVStreamFocus) {
        switch item {
        case .choice(let choice):
            if !screen.isBusy || acceptsBusyChoice { choose(choice) }
        case .tile(.resume): resume()
        case .tile(.settings): menu = .settings
        case .tile(.analog):
            resume()
            // A new frame rate connects again first.
            if player == nil { pressesAnalogOnceConnected = true } else { padInput.pressAnalogButton() }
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
            if continued == nil { preferences.setFrameRate(frameRate, forRomId: game.romId) }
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

    var isQualityForNextStart: Bool { quality != sessionQuality }

    /// tvOS only switches the TV to 50 Hz when the player allowed it.
    var needsFrameRateMatching: Bool {
        frameRate == .fifty && !display.isDisplayCriteriaMatchingEnabled
    }

    private func ignoreAccidentalPresses() {
        acceptsBusyChoice = false
        busyChoiceTask?.cancel()
        busyChoiceTask = Task {
            try? await sleep(Self.accidentalPressTime)
            if !Task.isCancelled { acceptsBusyChoice = true }
        }
    }

    private func choose(_ choice: TVStreamDialog.Choice) {
        guard case .dialog(let dialog) = screen, dialog.choices.contains(choice) else { return }
        switch choice {
        case .continuePlaying:
            guard let running = dialog.running else { return }
            begin(showing: .starting, continuing: running) { $0.continuePlaying(running) }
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
        case .tryAgain, .streamAgain: beginGame()
        case .reconnect, .playHere:
            reconnects = 0
            reconnect(showing: .connecting)
        case .leaveRunning: leaveRunning()
        case .cancel where mayRunElsewhere && followsSession: leaveRunning()
        case .saveAndQuit, .releaseAgain: leave()
        // The game was on already, so the player wants to know whether it is saved.
        case .cancel where hasConnected && followsSession: leave()
        // Also after a failed start, which may have reserved the server.
        case .cancel, .close: closeNow()
        }
    }
}
