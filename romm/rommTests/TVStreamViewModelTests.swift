import Foundation
import os
import Testing
@testable import romm

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct TVStreamViewModelTests {
    typealias Dialog = TVStreamDialog

    static let room = StreamRoom(address: URL(string: "https://play.example/")!, token: nil)
    static let running = RunningStream(
        session: StreamingSession(platform: "ps2", container: nil, claimedAt: "earlier"), romName: "Other Game"
    )

    @MainActor private final class Setup {
        let coordinator = FakeStreamingSessionCoordinator()
        let preferences = FakeStreamingPreferences()
        let pad = FakeTVStreamPad()
        let display = FakeDisplay()
        let audio = FakeStreamAudioSession()
        let background = FakeBackgroundTime()
        let clock = HeldClock()
        var players: [FakeStreamPlayer] = []
        private(set) var viewModel: TVStreamViewModel!

        init(platform: String = "ps2") {
            viewModel = TVStreamViewModel(
                game: TVStreamGame(romId: 7, name: "Game", coverURL: nil, platformSlug: platform, expectedFrameRate: .fifty),
                coordinator: coordinator, preferences: preferences,
                selectButtonPreference: FakeSelect(), controlsHintPreference: FakeHint(),
                pad: pad, display: display, audioSession: audio, backgroundTime: background,
                sleep: { [clock] in try await clock.sleep($0) }
            ) { [weak self] _, quality, frameRate, onEvent in
                let player = FakeStreamPlayer(quality: quality, frameRate: frameRate, onEvent: onEvent)
                self?.players.append(player)
                return player
            }
        }

        var player: FakeStreamPlayer { players.last! }

        func continueOther() async {
            viewModel.start()
            coordinator.state = .failed(.alreadyPlaying(TVStreamViewModelTests.running))
            await until { self.viewModel.focusItems.contains(.choice(.continuePlaying)) }
            viewModel.activate(.choice(.continuePlaying))
        }

        func play() async {
            viewModel.start()
            coordinator.state = .ready(TVStreamViewModelTests.room)
            await until { !self.players.isEmpty }
            player.report(.connected)
            await until { self.viewModel.screen == .playing }
        }
    }

    @MainActor private final class FakeDisplay: PDisplayCriteriaMatching {
        var isDisplayCriteriaMatchingEnabled = true
        var requestedRefreshRate: Double?
    }

    @MainActor private final class FakeSelect: PSelectButtonPreference { var chosen: SelectButton? }
    @MainActor private final class FakeHint: PControlsHintPreference { var isEnabled = true }

    // MARK: - Start

    @Test func startsAndPlays() async {
        let setup = Setup()
        setup.viewModel.start()
        #expect(setup.viewModel.screen == .dialog(.reserving))
        setup.coordinator.state = .launching(isUnpacking: true)
        await until { setup.viewModel.screen == .dialog(.unpacking) }
        setup.coordinator.state = .ready(Self.room)
        await until { setup.viewModel.screen == .dialog(.connecting) }
        #expect(setup.pad.isNavigatingMenu)

        setup.player.report(.connected)
        await until { setup.viewModel.screen == .playing }
        #expect(setup.player.isRunning && setup.pad.isConnected && !setup.pad.isNavigatingMenu)
        #expect(setup.player.quality == .standard)
        #expect(setup.display.requestedRefreshRate == 50)
        #expect(setup.coordinator.calls == [.start(romId: 7, memoryCard: nil)])
    }

    @Test func waitsForTheGameBeforeToBeGivenBack() async {
        let setup = Setup()
        setup.coordinator.refusals = 1
        setup.viewModel.start()
        #expect(setup.viewModel.screen == .dialog(.savingPreviousGame))
        await until { setup.coordinator.calls.count == 3 }
        #expect(setup.coordinator.calls[1...] == [.end(saving: true), .start(romId: 7, memoryCard: nil)])
        await until { setup.viewModel.screen == .dialog(.reserving) }
    }

    @Test func tellsWhenTheGameBeforeIsNeverGivenBack() async {
        let setup = Setup()
        setup.coordinator.refusals = 1
        setup.coordinator.holdsEnd = true
        setup.viewModel.start()
        let expected = TVStreamViewModel.Screen.dialog(.failed(.streamingServerUnreachable))
        await setup.clock.pass(.seconds(30), until: { setup.viewModel.screen == expected })
        #expect(setup.viewModel.focusItems == [.choice(.tryAgain), .choice(.cancel)])
        setup.coordinator.holdsEnd = false
        setup.viewModel.activate(.choice(.tryAgain))
        #expect(setup.viewModel.screen == .dialog(.reserving))
    }

    @Test func backClosesAStartThatFailed() async {
        let setup = Setup()
        setup.viewModel.start()
        setup.coordinator.state = .failed(.streamingServerUnreachable)
        await until { setup.viewModel.focusItems.contains(.choice(.tryAgain)) }
        setup.viewModel.exitPressed()
        #expect(setup.viewModel.screen == .closed)
    }

    @Test func aNewDialogStartsAtItsFirstChoice() async {
        let setup = Setup()
        setup.viewModel.start()
        #expect(setup.viewModel.focusItems == [.choice(.cancel)])
        setup.coordinator.state = .failed(.streamingServerUnreachable)
        await until { setup.viewModel.focusItems.contains(.choice(.tryAgain)) }
        #expect(setup.viewModel.focus(after: .choice(.cancel), in: setup.viewModel.focusItems) == .choice(.tryAgain))
    }

    @Test func theFocusStaysInTheMenuWhenItsRowsChange() async {
        let setup = Setup()
        await setup.play()
        setup.pad.onMenuRequested?()
        #expect(setup.viewModel.focus(after: .tile(.quit), in: setup.viewModel.focusItems) == .tile(.quit))
        #expect(setup.viewModel.focus(after: .closeSettings, in: setup.viewModel.focusItems) == .tile(.resume))
    }

    /// The server can still reserve after the app gave up.
    @Test func leavingTheAppAfterAFailedStartGivesTheServerBack() async {
        let setup = Setup()
        setup.coordinator.holdsEnd = true
        setup.viewModel.start()
        setup.coordinator.state = .failed(.streamingServerUnreachable)
        await until { setup.viewModel.focusItems.contains(.choice(.tryAgain)) }
        setup.viewModel.setInBackground(true)
        #expect(setup.background.isRunning)
        setup.coordinator.holdsEnd = false
        await until { !setup.background.isRunning }
        #expect(setup.coordinator.calls.last == .end(saving: true))
    }

    @Test func aStartThatFailsWhileTheAppIsAwayGivesTheServerBack() async {
        let setup = Setup()
        setup.viewModel.start()
        setup.viewModel.setInBackground(true)
        setup.coordinator.state = .failed(.streamingServerUnreachable)
        await until { setup.viewModel.focusItems.contains(.choice(.tryAgain)) }
        await setup.clock.pass(.seconds(10), until: { !setup.background.isRunning })
        #expect(setup.coordinator.calls.last == .end(saving: true))
    }

    /// Another game can use the sound long before the server answers.
    @Test func cancellingGivesTheSoundBackWithoutWaitingForTheServer() async {
        let setup = Setup()
        setup.coordinator.holdsEnd = true
        setup.viewModel.start()
        setup.viewModel.exitPressed()
        await until { setup.audio.returns == 1 }
        setup.coordinator.holdsEnd = false
        await until { !setup.background.isRunning }
        #expect(setup.audio.returns == 1)
    }

    @Test func quittingCanBeClosedWhenTheServerDoesNotAnswer() async {
        let setup = Setup()
        await setup.play()
        setup.coordinator.holdsEnd = true
        setup.viewModel.exitPressed()
        setup.viewModel.activate(.tile(.quit))
        await setup.clock.pass(.seconds(30), until: { setup.viewModel.screen == .dialog(.closingSlowly) })
        setup.viewModel.exitPressed()
        #expect(setup.viewModel.screen == .closed)
        setup.coordinator.stateAfterEnd = .failed(.notReleased)
        setup.coordinator.holdsEnd = false
        await until { !setup.background.isRunning }
        #expect(setup.viewModel.screen == .closed)
        #expect(setup.audio.returns == 1)
    }

    @Test func cancellingAReconnectTellsWhenTheGameCouldNotBeEnded() async {
        let setup = Setup()
        await setup.play()
        setup.coordinator.stateAfterEnd = .failed(.notReleased)
        setup.player.report(.closed(.noPicture))
        await until { setup.viewModel.focusItems.contains(.choice(.reconnect)) }
        setup.viewModel.activate(.choice(.reconnect))
        setup.viewModel.exitPressed()
        await until { setup.viewModel.screen == .dialog(.failed(.notReleased)) }
    }

    /// The server is told meanwhile, also when the player leaves the app then.
    @Test func cancellingAStartClosesAtOnce() async {
        let setup = Setup()
        setup.coordinator.holdsEnd = true
        setup.viewModel.start()
        setup.viewModel.exitPressed()
        #expect(setup.viewModel.screen == .closed)
        #expect(setup.background.isRunning)
        setup.coordinator.holdsEnd = false
        await until { !setup.background.isRunning }
        #expect(setup.coordinator.calls.last == .end(saving: true))
    }

    /// Nobody can ask the server how long it still saves.
    @Test func keepsWaitingWhileThePreviousGameIsSaved() async {
        let setup = Setup()
        setup.viewModel.start()
        for round in 2...5 {
            setup.coordinator.state = .failed(.savingPreviousGame)
            await until { setup.coordinator.calls.count == round }
            #expect(setup.viewModel.screen == .dialog(.savingPreviousGame))
        }
        setup.coordinator.state = .failed(.savingPreviousGame)
        await until { setup.viewModel.screen == .dialog(.failed(.savingPreviousGame)) }
        #expect(setup.coordinator.calls.count == 5)
    }

    @Test func offersWhatToDoAboutARunningGame() async {
        for (choice, expected) in [
            (Dialog.Choice.continuePlaying, FakeStreamingSessionCoordinator.Call.continuePlaying(claimedAt: "earlier")),
            (.replaceRunning, .replace(claimedAt: "earlier", romId: 7)),
        ] {
            let setup = Setup()
            setup.viewModel.start()
            setup.coordinator.state = .failed(.alreadyPlaying(Self.running))
            await until { setup.viewModel.focusItems.contains(.choice(choice)) }
            setup.viewModel.activate(.choice(choice))
            #expect(setup.coordinator.calls.last == expected)
        }
    }

    @Test(arguments: [(Dialog.Choice.keepMemoryCard, MemoryCardDecision.keep), (.startFresh, .startFresh)])
    func passesTheDecisionAboutAMemoryCardOn(choice: Dialog.Choice, decision: MemoryCardDecision) async {
        let setup = Setup()
        setup.viewModel.start()
        setup.coordinator.state = .failed(.memoryCardFound(FoundMemoryCard(fileCount: 1, totalBytes: 1, gameCodes: [])))
        await until { setup.viewModel.focusItems.contains(.choice(choice)) }
        setup.viewModel.activate(.choice(choice))
        #expect(setup.coordinator.calls.last == .start(romId: 7, memoryCard: decision))
    }

    /// A start without a clear answer may have reserved the server.
    @Test func closingAFailedStartStillGivesTheServerBack() async {
        let setup = Setup()
        setup.viewModel.start()
        setup.coordinator.state = .failed(.unreachable)
        await until { setup.viewModel.screen == .dialog(.failed(.unreachable)) }
        setup.viewModel.goBack()
        #expect(setup.viewModel.screen == .closed)
        await until { setup.coordinator.calls.last == .end(saving: true) }
    }

    // MARK: - Connection

    @Test func comesBackAfterALostConnection() async {
        let setup = Setup()
        await setup.play()
        setup.player.report(.closed(.connectionLost))
        await until { setup.viewModel.screen == .dialog(.reconnecting) }
        #expect(!setup.pad.isConnected)
        await setup.clock.pass(.seconds(1), until: { setup.players.count == 2 })
        setup.player.report(.connected)
        await until { setup.viewModel.screen == .playing }
    }

    @Test func ignoresAConnectionThatWasReplaced() async {
        let setup = Setup()
        await setup.play()
        setup.player.report(.closed(.connectionLost))
        await setup.clock.pass(.seconds(1), until: { setup.players.count == 2 })
        setup.players[1].report(.connected)
        await until { setup.viewModel.screen == .playing }
        setup.players[0].report(.closed(.connectionLost))
        for _ in 0..<20 { await Task.yield() }
        #expect(setup.viewModel.screen == .playing)
    }

    @Test func givesUpSoonWhenTheStreamNeverOpened() async {
        let setup = Setup()
        setup.viewModel.start()
        setup.coordinator.state = .ready(Self.room)
        for attempt in 1...6 {
            await setup.clock.pass(.seconds(1), until: { setup.players.count == attempt })
            setup.player.report(.closed(.connectionLost))
        }
        await until { setup.viewModel.screen == .dialog(.closed(.connectionLost, wasConnected: false)) }
        #expect(setup.coordinator.calls.last == .end(saving: true))
    }

    /// The game may go on over there, so leaving here must not end it by itself.
    @Test func leavesTheGameAloneWhenAnotherDeviceTookOver() async {
        let setup = Setup()
        await setup.play()
        setup.player.report(.closed(.endedByServer))
        await until { setup.viewModel.screen == .dialog(.closed(.endedByServer, wasConnected: true)) }
        #expect(!setup.coordinator.calls.contains(.end(saving: true)))
        setup.viewModel.activate(.choice(.playHere))
        await setup.clock.pass(.seconds(1), until: { setup.players.count == 2 })
    }

    @Test(arguments: [StreamClosure.untrustedCertificate, .unencrypted, .rejected])
    func givesTheServerBackWhenTheStreamCannotBeShown(closure: StreamClosure) async {
        let setup = Setup()
        await setup.play()
        setup.player.report(.closed(closure))
        await until { setup.viewModel.screen == .dialog(.closed(closure, wasConnected: true)) }
        #expect(setup.coordinator.calls.last == .end(saving: true))
    }

    /// A button of the game that is still being tapped lands on the dialog.
    @Test func tappingOnWhileTheConnectionDropsDoesNotQuit() async {
        let setup = Setup()
        await setup.play()
        setup.player.report(.closed(.connectionLost))
        await until { setup.viewModel.screen == .dialog(.reconnecting) }
        setup.viewModel.activate(.choice(.saveAndQuit))
        #expect(setup.viewModel.screen == .dialog(.reconnecting))
        await setup.clock.pass(.seconds(2), until: {
            setup.viewModel.activate(.choice(.saveAndQuit))
            return setup.viewModel.screen != .dialog(.reconnecting)
        })
        #expect(setup.viewModel.screen == .dialog(.closing))
    }

    @Test func aGameThatGoesOnElsewhereCanBeLeftAlone() async {
        let setup = Setup()
        await setup.play()
        setup.player.report(.closed(.endedByServer))
        await until { setup.viewModel.focusItems.contains(.choice(.leaveRunning)) }
        setup.viewModel.exitPressed()
        #expect(setup.viewModel.screen == .closed)
        #expect(setup.coordinator.calls.last == .leaveRunning)
    }

    @Test func cancellingBeforeARunningGameOpenedLeavesItAlone() async {
        let setup = Setup()
        await setup.continueOther()
        setup.viewModel.exitPressed()
        #expect(setup.viewModel.screen == .closed)
        #expect(setup.coordinator.calls.last == .leaveRunning)
        #expect(!setup.coordinator.calls.contains(.end(saving: true)))
    }

    @Test func showsTheGameThatIsContinuedInsteadOfTheOpenedOne() async {
        let setup = Setup(platform: "ngc")
        await setup.continueOther()
        #expect(setup.viewModel.title == "Other Game")
        #expect(setup.viewModel.tiles.contains(.analog))
        setup.viewModel.step(.frameRate, by: 1)
        #expect(setup.preferences.frameRates.isEmpty)
    }

    // MARK: - Leaving

    @Test func savesAndQuits() async {
        let setup = Setup()
        await setup.play()
        setup.pad.onMenuRequested?()
        #expect(setup.viewModel.focusItems.first == .tile(.resume))
        setup.viewModel.activate(.tile(.quit))
        #expect(setup.viewModel.screen == .dialog(.closing))
        #expect(!setup.player.isRunning)
        await until { setup.viewModel.screen == .closed }
        #expect(setup.coordinator.calls.last == .end(saving: true))
        #expect(setup.audio.returns == 1)
        #expect(setup.pad.isDetached)
        #expect(setup.display.requestedRefreshRate == nil)
    }

    @Test func tellsWhenTheServerCouldNotBeToldAndCanStillClose() async {
        let setup = Setup()
        await setup.play()
        setup.coordinator.stateAfterEnd = .failed(.notReleased)
        setup.viewModel.exitPressed()
        setup.viewModel.activate(.tile(.quit))
        await until { setup.viewModel.screen == .dialog(.failed(.notReleased)) }
        setup.viewModel.activate(.choice(.close))
        #expect(setup.viewModel.screen == .closed)
    }

    @Test func endsAnOlderGameThatTurnsUpWhileLeaving() async {
        let setup = Setup()
        await setup.play()
        setup.coordinator.stateAfterEnd = .failed(.alreadyPlaying(Self.running))
        setup.viewModel.exitPressed()
        setup.viewModel.activate(.tile(.quit))
        await until { setup.viewModel.screen == .dialog(.stillRunning(Self.running)) }

        setup.coordinator.stateAfterEnd = .ended(byServer: false, reason: nil)
        setup.viewModel.activate(.choice(.endRunning))
        await until { setup.viewModel.screen == .closed }
        #expect(setup.coordinator.calls.suffix(2) == [.continuePlaying(claimedAt: "earlier"), .end(saving: true)])
    }

    @Test func tellsWhenTheServerEndedTheGame() async {
        let setup = Setup()
        await setup.play()
        setup.coordinator.state = .ended(byServer: true, reason: "maintenance")
        await until { setup.viewModel.screen == .dialog(.ended(reason: "maintenance")) }
        #expect(!setup.player.isRunning)
    }

    @Test func aScreenThatIsTakenAwayGivesTheServerBack() async {
        let setup = Setup()
        await setup.play()
        setup.viewModel.dismissed()
        #expect(!setup.player.isRunning)
        await until { setup.coordinator.calls.last == .end(saving: true) }
    }

    // MARK: - Background

    @Test func aShortLookAtTheHomeScreenKeepsTheGame() async {
        let setup = Setup()
        await setup.play()
        setup.viewModel.setInBackground(true)
        #expect(!setup.player.isRunning && setup.background.isRunning)
        #expect(setup.display.requestedRefreshRate == nil)
        setup.viewModel.setInBackground(false)
        #expect(setup.players.count == 2 && !setup.background.isRunning)
        setup.player.report(.connected)
        await until { setup.viewModel.screen == .playing }
        #expect(!setup.coordinator.calls.contains(.end(saving: true)))
    }

    @Test func stayingAwaySavesAndEndsTheGame() async {
        let setup = Setup()
        await setup.play()
        setup.viewModel.setInBackground(true)
        await setup.clock.pass(.seconds(10), until: { setup.viewModel.screen == .dialog(.leftApp) })
        #expect(setup.coordinator.calls.last == .end(saving: true))
        await until { !setup.background.isRunning }
        setup.viewModel.setInBackground(false)
        #expect(setup.players.count == 1)
    }

    @Test func leavingTheAppDoesNotEndAGameThatGoesOnElsewhere() async {
        let setup = Setup()
        await setup.play()
        setup.player.report(.closed(.endedByServer))
        await until { setup.viewModel.focusItems.contains(.choice(.playHere)) }
        setup.viewModel.setInBackground(true)
        #expect(!setup.background.isRunning)
        #expect(!setup.coordinator.calls.contains(.end(saving: true)))
    }

    // MARK: - Menu

    /// One connection, not one for every step on the way.
    @Test func aNewFrameRateIsAskedForOnceTheMenuCloses() async {
        let setup = Setup()
        await setup.play()
        setup.viewModel.exitPressed()
        setup.viewModel.activate(.tile(.settings))
        for _ in 0..<3 { setup.viewModel.step(.frameRate, by: 1) }
        #expect(setup.players.count == 1)
        setup.viewModel.goBack()
        setup.viewModel.goBack()
        #expect(setup.viewModel.screen == .dialog(.changingFrameRate))
        await setup.clock.pass(.seconds(1), until: { setup.players.count == 2 })
        #expect(setup.player.frameRate == .sixty && setup.preferences.frameRates == [7: .sixty])
    }

    @Test func aNewQualityWaitsForTheNextStart() async {
        let setup = Setup()
        await setup.play()
        setup.viewModel.exitPressed()
        setup.viewModel.activate(.tile(.settings))
        setup.viewModel.step(.quality, by: 1)
        #expect(setup.viewModel.isQualityForNextStart && setup.preferences.quality == .high)
        setup.viewModel.goBack()
        setup.viewModel.goBack()
        #expect(setup.players.count == 1 && setup.player.isRunning)

        // A lost connection comes back with the size the stream has.
        setup.player.report(.closed(.connectionLost))
        await setup.clock.pass(.seconds(1), until: { setup.players.count == 2 })
        #expect(setup.player.quality == .standard)

        setup.coordinator.state = .ended(byServer: true, reason: nil)
        await until { setup.viewModel.focusItems.contains(.choice(.streamAgain)) }
        setup.viewModel.activate(.choice(.streamAgain))
        setup.coordinator.state = .ready(Self.room)
        await until { setup.players.count == 3 }
        #expect(setup.player.quality == .high)
    }

    @Test func aMenuWithoutAChangeKeepsTheConnection() async {
        let setup = Setup()
        await setup.play()
        setup.pad.onMenuRequested?()
        #expect(setup.pad.isNavigatingMenu)
        setup.pad.onMenuRequested?()
        #expect(setup.viewModel.menu == nil && !setup.pad.isNavigatingMenu)
        #expect(setup.players.count == 1 && setup.player.isRunning)
    }

    /// Mashing buttons while waiting must not cancel the start.
    @Test func backDoesNotCancelAStart() {
        let setup = Setup()
        setup.viewModel.start()
        setup.viewModel.goBack()
        #expect(setup.viewModel.screen == .dialog(.reserving))
        setup.viewModel.exitPressed()
        #expect(setup.viewModel.screen == .closed)
    }

    @Test func theAnalogButtonWaitsForANewFrameRate() async {
        let setup = Setup()
        await setup.play()
        setup.viewModel.exitPressed()
        setup.viewModel.step(.frameRate, by: 1)
        setup.viewModel.activate(.tile(.analog))
        #expect(setup.pad.analogPresses == 0)
        await setup.clock.pass(.seconds(1), until: { setup.players.count == 2 })
        setup.player.report(.connected)
        await until { setup.viewModel.screen == .playing }
        #expect(setup.pad.analogPresses == 1)
    }

    @Test func offersTheAnalogButtonOnlyForPS2() {
        #expect(Setup(platform: "ps2").viewModel.tiles.contains(.analog))
        #expect(!Setup(platform: "ngc").viewModel.tiles.contains(.analog))
    }

    @Test func aPadMovesThroughRowsAndLists() {
        let tiles: [TVStreamFocus] = [.tile(.resume), .tile(.settings), .tile(.quit)]
        #expect(TVStreamFocus.next(after: tiles[0], by: .right, in: tiles) == tiles[1])
        #expect(TVStreamFocus.next(after: tiles[2], by: .right, in: tiles) == tiles[2])
        #expect(TVStreamFocus.next(after: tiles[0], by: .down, in: tiles) == nil)
        let settings: [TVStreamFocus] = [.setting(.quality), .closeSettings]
        #expect(TVStreamFocus.next(after: settings[0], by: .down, in: settings) == .closeSettings)
        #expect(TVStreamFocus.next(after: settings[0], by: .right, in: settings) == nil)
    }
}

@MainActor
private func until(_ condition: () -> Bool) async {
    while !condition(), !Task.isCancelled { await Task.yield() }
}

/// Sleeps last until the test lets time pass.
private nonisolated final class HeldClock: Sendable {
    private struct Sleeper {
        let duration: Duration
        let continuation: CheckedContinuation<Void, Error>
    }

    private let sleepers = OSAllocatedUnfairLock(initialState: [UUID: Sleeper]())

    func sleep(_ duration: Duration) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                sleepers.withLock { $0[id] = Sleeper(duration: duration, continuation: continuation) }
                if Task.isCancelled { cancel(id) }
            }
        } onCancel: {
            cancel(id)
        }
    }

    /// Wakes everybody who waits for `duration`, until `condition` holds.
    @MainActor
    func pass(_ duration: Duration, until condition: () -> Bool) async {
        while !condition(), !Task.isCancelled {
            let woken = sleepers.withLock { sleepers in
                let woken = sleepers.filter { $0.value.duration == duration }
                woken.keys.forEach { sleepers[$0] = nil }
                return woken.values.map(\.continuation)
            }
            woken.forEach { $0.resume() }
            await Task.yield()
        }
    }

    private func cancel(_ id: UUID) {
        sleepers.withLock { $0.removeValue(forKey: id) }?.continuation.resume(throwing: CancellationError())
    }
}
