import Foundation
import os
import Testing
@testable import romm

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct StreamingSessionCoordinatorTests {
    private typealias Fake = FakeStreamingSessionRepository
    private static let timeout = APIClientError.networkError(URLError(.timedOut))
    private static let offline = APIClientError.networkError(URLError(.notConnectedToInternet))
    private static let other = RunningStream(
        session: StreamingSession(platform: "ngc", container: nil, claimedAt: "earlier"), romName: "Game"
    )

    private let repository = Fake()

    // MARK: - Leave running

    @Test func aGameThatGoesOnElsewhereIsNotEnded() async {
        let clock = FakeClock(stopsAfter: 1)
        let coordinator = makeCoordinator(clock)
        coordinator.continuePlaying(Self.other)
        await clock.waitUntilStopped()
        #expect(coordinator.state == .ready(Fake.room))

        coordinator.leaveRunning()
        #expect(coordinator.state == .ended(byServer: false, reason: nil))
        await coordinator.end(saving: true)
        #expect(!repository.calls.contains(.release(claimedAt: "earlier", saving: true)))
    }

    // MARK: - Start

    @Test func reservesWaitsAndPlays() async {
        repository.statuses = [
            .success(.launching(isUnpacking: false)), .success(.launching(isUnpacking: true)), .success(.ready(Fake.room)),
        ]
        let clock = FakeClock(stopsAfter: 2)
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: .keep)
        #expect(coordinator.state == .reserving)
        await clock.waitUntilStopped()

        #expect(coordinator.state == .ready(Fake.room))
        #expect(repository.calls == [.claim(romId: 7, memoryCard: .keep), .status, .status, .status, .heartbeat])
        #expect(clock.sleeps == [.seconds(1), .seconds(1), .seconds(30)])
    }

    @Test func waitsWhileThePreviousGameIsSaved() async {
        repository.claims = [.failure(StreamingError.savingPreviousGame), .success(Fake.session)]
        let clock = FakeClock(stopsAfter: 1)
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()
        #expect(coordinator.state == .ready(Fake.room))
        #expect(clock.sleeps == [.seconds(3), .seconds(30)])
    }

    /// The game before can leave another card than the one the player saw.
    @Test func asksAgainBeforeDiscardingTheCardOfAnotherGame() async {
        repository.claims = [.failure(StreamingError.savingPreviousGame), .failure(StreamingError.memoryCardFound(nil))]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: .startFresh)
        await over(coordinator)
        #expect(repository.calls == [.claim(romId: 7, memoryCard: .startFresh), .claim(romId: 7, memoryCard: nil)])
    }

    @Test func unpackingMayTakeLong() async {
        repository.statuses = Array(repeating: .success(.launching(isUnpacking: true)), count: 700) + [.success(.ready(Fake.room))]
        let clock = FakeClock(stopsAfter: 700)
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()
        #expect(coordinator.state == .ready(Fake.room))
    }

    @Test func doesNotWaitForeverForThePreviousGame() async {
        repository.claims = [.failure(StreamingError.savingPreviousGame)]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .failed(.savingPreviousGame))
        #expect(!hasReleased)
    }

    @Test(arguments: [timeout, StreamingError.unreachable] as [Error])
    func asksAgainAfterAnAnswerThatNeverArrived(error: Error) async {
        repository.claims = [.failure(error), .success(Fake.session)]
        let clock = FakeClock(stopsAfter: 1)
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()
        #expect(coordinator.state == .ready(Fake.room))
    }

    /// It can be the lost claim or an older game, only the player knows.
    @Test func leavesTheChoiceWhenAGameRunsAfterALostAnswer() async {
        repository.claims = [.failure(Self.timeout), .failure(StreamingError.alreadyPlaying(Self.other))]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .failed(.alreadyPlaying(Self.other)))
        #expect(!hasReleased)
    }

    @Test(arguments: [
        StreamingError.notAllowed, .notStreamable, .busy, .memoryCardFound(nil), .alreadyPlaying(other), .launchFailed,
    ])
    func tellsWhyTheServerDeclined(error: StreamingError) async {
        repository.claims = [.failure(error)]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .failed(error))
        #expect(!hasReleased)
    }

    @Test func tellsWhenTheServerIsUnreachable() async {
        repository.claims = [.failure(Self.offline)]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .failed(.unreachable))
    }

    // MARK: - The streaming server is gone

    /// The server still tries to reach it and can reserve after all.
    @Test func aReservationThatComesTooLateIsGivenBack() async {
        repository.holdsClaims = true
        let coordinator = makeCoordinator(limitPasses: true)
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .failed(.streamingServerUnreachable))
        #expect(!hasReleased)

        repository.holdsClaims = false
        await until { hasReleased }
        #expect(repository.calls == [.claim(romId: 7, memoryCard: nil), .release(claimedAt: "now", saving: true)])
    }

    @Test func doesNotBlameTheStreamingServerWhenRomMIsGone() async {
        repository.holdsClaims = true
        repository.reachable = false
        let coordinator = makeCoordinator(limitPasses: true)
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .failed(.unreachable))
    }

    /// The time RomM was gone is no silence of the container.
    @Test func aSlowAnswerAfterARestartOfRomMDoesNotEndTheLaunch() async {
        let time = FakeTime()
        repository.statuses = [.failure(Self.offline), .success(.launching(isUnpacking: false)), .success(.ready(Fake.room))]
        repository.onStatus = { [repository] in
            time.pass(.seconds(repository.calls.contains(.status) ? 5 : 35))
        }
        let clock = FakeClock(stopsAfter: 2)
        let coordinator = makeCoordinator(clock, now: time.now)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()
        #expect(coordinator.state == .ready(Fake.room))
    }

    /// The server would only answer that the player's own claim is in the way.
    @Test func tryingAgainWaitsForTheLateReservation() async {
        repository.holdsClaims = true
        let coordinator = makeCoordinator(limitPasses: true)
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.start(romId: 7, memoryCard: nil))
        await over(coordinator)
        #expect(coordinator.state == .failed(.streamingServerUnreachable))
        #expect(repository.calls.count == 1)
    }

    @Test func endingAfterTheLimitWaitsForTheLateReservation() async {
        repository.holdsClaims = true
        let coordinator = makeCoordinator(limitPasses: true)
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        let ending = Task { await coordinator.end(saving: true) }
        repository.holdsClaims = false
        await ending.value
        #expect(hasReleased)
    }

    /// The server needs 5 seconds to notice that the container is silent.
    @Test func aLaunchWithoutASignOfTheContainerFails() async {
        let time = FakeTime()
        repository.statuses = [.success(.launching(isUnpacking: false))]
        repository.onStatus = { time.pass(.seconds(5)) }
        let coordinator = makeCoordinator(now: time.now)
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .failed(.streamingServerUnreachable))
        #expect(repository.calls.filter { $0 == .status }.count == 6)
        await until { hasReleased }
    }

    @Test(arguments: [(false, Duration.seconds(1)), (true, .seconds(5))])
    func aSlowStartIsNotCutShort(isUnpacking: Bool, answerTime: Duration) async {
        let time = FakeTime()
        repository.statuses = Array(repeating: .success(.launching(isUnpacking: isUnpacking)), count: 300) + [.success(.ready(Fake.room))]
        repository.onStatus = { time.pass(answerTime) }
        let clock = FakeClock(stopsAfter: 300)
        let coordinator = makeCoordinator(clock, now: time.now)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()
        #expect(coordinator.state == .ready(Fake.room))
    }

    // MARK: - Failures give the server back

    @Test(arguments: [
        (Result<StreamingSessionStatus, Error>.success(.launching(isUnpacking: false)), StreamingError.launchTimedOut),
        (.failure(timeout), .unreachable),
        (.failure(APIClientError.invalidResponse(403, "")), .notAllowed),
        (.failure(StreamingError.invalidRoomAddress), .invalidRoomAddress),
    ])
    func aFailedLaunchReleasesTheSession(status: Result<StreamingSessionStatus, Error>, expected: StreamingError) async {
        repository.statuses = [status]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        await until { hasReleased }
        #expect(coordinator.state == .failed(expected))
        #expect(repository.calls.last == .release(claimedAt: "now", saving: true))
    }

    @Test func aFewMissedPollsAreNoFailure() async {
        repository.statuses = Array(repeating: .failure(Self.offline), count: 5)
            + [.failure(APIClientError.invalidResponse(429, "")), .success(.ready(Fake.room))]
        let clock = FakeClock(stopsAfter: 6)
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()
        #expect(coordinator.state == .ready(Fake.room))
        #expect(clock.sleeps.prefix(6).reduce(.zero, +) == .seconds(45))
    }

    @Test func aSessionTheServerNoLongerKnowsHasEnded() async {
        repository.statuses = [.failure(APIClientError.invalidResponse(404, ""))]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .ended(byServer: true, reason: nil))
        #expect(!hasReleased)
    }

    @Test func aLaunchTheServerGaveUpNeedsNoRelease() async {
        repository.statuses = [.success(.ended(reason: nil))]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .failed(.launchFailed))
        #expect(!hasReleased)
    }

    @Test func theNextStartWaitsForTheRelease() async {
        repository.statuses = [.failure(StreamingError.invalidRoomAddress), .success(.ready(Fake.room))]
        repository.releases = [.failure(Self.timeout), .success(())]
        let clock = FakeClock(stopsAfter: 1)
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        coordinator.start(romId: 8, memoryCard: nil)
        await clock.waitUntilStopped()
        let release = Fake.Call.release(claimedAt: "now", saving: true)
        #expect(repository.calls == [
            .claim(romId: 7, memoryCard: nil), .status, release, release,
            .claim(romId: 8, memoryCard: nil), .status, .heartbeat,
        ])
    }

    // MARK: - Heartbeat

    @Test func missedHeartbeatsDoNotEndTheGame() async {
        repository.heartbeats = [.failure(Self.timeout), .failure(APIClientError.invalidResponse(502, "")), .success(true)]
        let clock = FakeClock(stopsAfter: 3)
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()
        #expect(coordinator.state == .ready(Fake.room))
    }

    @Test func tellsWhenTheServerEndedTheGame() async {
        repository.statuses = [.success(.ready(Fake.room)), .success(.ended(reason: "maintenance"))]
        repository.heartbeats = [.success(true), .success(false)]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .ended(byServer: true, reason: "maintenance"))
        #expect(!hasReleased)
    }

    @Test func aRefusedHeartbeatIsNoEndWhileTheServerStillReportsTheGame() async {
        repository.heartbeats = [.success(false), .success(true)]
        let clock = FakeClock(stopsAfter: 1)
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()
        #expect(coordinator.state == .ready(Fake.room))
    }

    @Test func endsWhenTheServerRefusesTheAccount() async {
        repository.statuses = [.success(.ready(Fake.room)), .failure(APIClientError.authenticationRequired)]
        repository.heartbeats = [.success(false)]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        await until { hasReleased }
        #expect(coordinator.state == .failed(.notAllowed))
    }

    // MARK: - End

    @Test(arguments: [true, false])
    func endingGivesTheServerBack(saving: Bool) async {
        let clock = FakeClock(stopsAfter: 0)
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()

        await coordinator.end(saving: saving)

        #expect(coordinator.state == .ended(byServer: false, reason: nil))
        #expect(repository.calls.last == .release(claimedAt: "now", saving: saving))
        await coordinator.end(saving: saving)
        #expect(repository.calls.filter { $0 == .release(claimedAt: "now", saving: saving) }.count == 1)
    }

    /// The screen that ends the session is gone by then, and its tasks with it.
    @Test func endingWorksFromACancelledTask() async {
        let clock = FakeClock(stopsAfter: 0)
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()

        let task = Task { await coordinator.end(saving: true) }
        task.cancel()
        await task.value

        #expect(coordinator.state == .ended(byServer: false, reason: nil))
        #expect(hasReleased)
    }

    @Test func endingWhileReservingStillReleasesTheSession() async {
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await until { !repository.calls.isEmpty }

        await coordinator.end(saving: true)

        #expect(repository.calls == [.claim(romId: 7, memoryCard: nil), .release(claimedAt: "now", saving: true)])
        #expect(coordinator.state == .ended(byServer: false, reason: nil))
    }

    /// The first answer got lost, so the server may have reserved already.
    @Test func endingAfterALostAnswerFindsTheSessionAndReleasesIt() async {
        repository.claims = [.failure(Self.timeout), .failure(Self.offline), .success(Fake.session)]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await until { !repository.calls.isEmpty }
        await coordinator.end(saving: true)
        #expect(repository.calls.last == .release(claimedAt: "now", saving: true))
        #expect(coordinator.state == .ended(byServer: false, reason: nil))
    }

    @Test func endingTellsWhenNobodyKnowsWhetherTheServerReserved() async {
        repository.claims = [.failure(Self.timeout), .failure(Self.offline)]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await until { !repository.calls.isEmpty }
        await coordinator.end(saving: true)
        #expect(coordinator.state == .failed(.notReleased))

        // Back online, the session turns up after all.
        repository.claims = [.success(Fake.session)]
        await coordinator.end(saving: true)
        #expect(repository.calls.last == .release(claimedAt: "now", saving: true))
        #expect(coordinator.state == .ended(byServer: false, reason: nil))
    }

    @Test func aStartThatIsCutShortStillGivesBackTheSessionBefore() async {
        repository.releases = [.failure(Self.offline)]
        let clock = FakeClock(stopsAfter: 0, exceptFor: [.seconds(1), .seconds(3)])
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()
        await coordinator.end(saving: true)
        #expect(coordinator.state == .failed(.notReleased))

        repository.releases = [.success(())]
        coordinator.start(romId: 8, memoryCard: nil)
        await coordinator.end(saving: true)
        #expect(coordinator.state == .ended(byServer: false, reason: nil))
        #expect(!repository.calls.contains(.claim(romId: 8, memoryCard: nil)))
        #expect(repository.calls.last == .release(claimedAt: "now", saving: true))
    }

    /// Only the player can tell whether it is the lost claim or an older game.
    @Test func endingOffersTheGameThatTurnsUpAfterALostAnswer() async {
        repository.claims = [.failure(Self.timeout), .failure(StreamingError.alreadyPlaying(Self.other))]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: .startFresh)
        await until { !repository.calls.isEmpty }
        await coordinator.end(saving: true)
        #expect(coordinator.state == .failed(.alreadyPlaying(Self.other)))
        #expect(repository.calls.last == .claim(romId: 7, memoryCard: nil))
        #expect(!hasReleased)
    }

    /// The player ended it, so being offered it again is no change of mind.
    @Test func aGameThatWasEndedStaysEndedWhenTheServerOffersIt() async {
        repository.statuses = [.failure(StreamingError.invalidRoomAddress)]
        repository.releases = [.failure(Self.offline)]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        let offered = StreamingError.alreadyPlaying(RunningStream(session: Fake.session, romName: "Game"))
        repository.claims = [.failure(offered)]
        coordinator.start(romId: 8, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .failed(offered))

        repository.releases = [.success(())]
        await coordinator.end(saving: true)
        #expect(coordinator.state == .ended(byServer: false, reason: nil))
    }

    @Test func endingBeforeTheFirstStepStillReleasesTheRunningGame() async {
        for begin in [{ $0.continuePlaying(Self.other) }, { $0.replace(Self.other, withRomId: 7) }] as [(StreamingSessionCoordinator) -> Bool] {
            let coordinator = makeCoordinator()
            #expect(begin(coordinator))
            await coordinator.end(saving: true)
            #expect(repository.calls.last == .release(claimedAt: "earlier", saving: true))
            #expect(coordinator.state == .ended(byServer: false, reason: nil))
        }
        #expect(repository.calls.count == 2)
    }

    @Test func aLostClaimIsGivenBackBeforeAnotherGame() async {
        repository.claims = [.failure(Self.timeout)]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        repository.claims = [.success(Fake.session), .failure(StreamingError.notStreamable)]
        coordinator.start(romId: 8, memoryCard: nil)
        await over(coordinator)
        #expect(repository.calls.suffix(3) == [
            .claim(romId: 7, memoryCard: nil), .release(claimedAt: "now", saving: true), .claim(romId: 8, memoryCard: nil),
        ])
    }

    @Test func aLostClaimNobodyCanSettleIsNotForgotten() async {
        repository.claims = [.failure(Self.timeout)]
        repository.reachable = false
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        coordinator.start(romId: 8, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .failed(.unreachable))
        #expect(!repository.calls.contains(.claim(romId: 8, memoryCard: nil)))

        repository.claims = [.success(Fake.session)]
        await coordinator.end(saving: true)
        #expect(repository.calls.last == .release(claimedAt: "now", saving: true))
        #expect(coordinator.state == .ended(byServer: false, reason: nil))
    }

    @Test func offersTheGameOfALostClaimBeforeAnotherStarts() async {
        repository.claims = [.failure(Self.timeout)]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        repository.claims = [.failure(StreamingError.alreadyPlaying(Self.other))]
        coordinator.start(romId: 8, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .failed(.alreadyPlaying(Self.other)))
        #expect(!repository.calls.contains(.claim(romId: 8, memoryCard: nil)))
    }

    /// Asking once more could start a game that nobody wants anymore.
    @Test(arguments: [StreamingError.busy, .launchFailed])
    func aClearAnswerSettlesALostClaim(error: StreamingError) async {
        repository.claims = [.failure(Self.timeout), .failure(error)]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        await coordinator.end(saving: true)
        #expect(coordinator.state == .failed(error))
        #expect(repository.calls.count == 2)
    }

    @Test func aContinuedGameThatCouldNotBeGivenBackIsGivenBackAfterAFailure() async {
        repository.releases = [.failure(Self.offline)]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await until { coordinator.state == .ready(Fake.room) }
        await coordinator.end(saving: true)
        #expect(coordinator.state == .failed(.notReleased))

        repository.releases = [.success(())]
        repository.statuses = [.failure(StreamingError.invalidRoomAddress)]
        let before = repository.calls.count
        coordinator.continuePlaying(RunningStream(session: Fake.session, romName: nil))
        await over(coordinator)
        await coordinator.end(saving: true)
        #expect(repository.calls.dropFirst(before) == [.status, .release(claimedAt: "now", saving: true)])
    }

    /// The server names no container when it offers a game again.
    @Test func replacingAGameThatCouldNotBeDiscardedOnlySavesIt() async {
        let clock = FakeClock(stopsAfter: 0, exceptFor: [.seconds(1), .seconds(3)])
        repository.releases = [.failure(APIClientError.conflict(""))]
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()
        await coordinator.end(saving: false)
        let before = repository.calls.count

        repository.releases = [.success(())]
        repository.claims = [.failure(StreamingError.notStreamable)]
        let session = StreamingSession(platform: "ps2", container: nil, claimedAt: "now")
        coordinator.replace(RunningStream(session: session, romName: nil), withRomId: 8)
        await over(coordinator)
        #expect(repository.calls.dropFirst(before) == [.release(claimedAt: "now", saving: true), .claim(romId: 8, memoryCard: nil)])
    }

    @Test func aRefusedReleaseIsNotTriedForever() async {
        repository.statuses = [.failure(StreamingError.invalidRoomAddress)]
        repository.releases = [.failure(APIClientError.invalidResponse(403, ""))]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        await coordinator.end(saving: true)
        await coordinator.end(saving: true)
        #expect(repository.calls.filter { $0 == .release(claimedAt: "now", saving: true) }.count == 1)
    }

    @Test func discardingANewGameKeepsTheProgressOfTheOneBefore() async {
        let clock = FakeClock(stopsAfter: 0, exceptFor: [.seconds(1), .seconds(3)])
        repository.releases = [.failure(Self.offline)]
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()
        await coordinator.end(saving: true)

        repository.releases = [.success(())]
        coordinator.start(romId: 8, memoryCard: nil)
        await coordinator.end(saving: false)
        #expect(!repository.calls.contains(.release(claimedAt: "now", saving: false)))
        #expect(repository.calls.last == .release(claimedAt: "now", saving: true))
    }

    @Test func aSessionBeforeIsGivenBackAlthoughTheNextGameCannotBeStreamed() async {
        repository.statuses = [.failure(StreamingError.invalidRoomAddress)]
        repository.releases = [.failure(Self.offline)]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        repository.claims = [.failure(StreamingError.notStreamable)]
        coordinator.start(romId: 8, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .failed(.notStreamable))

        repository.releases = [.success(())]
        await coordinator.end(saving: true)
        #expect(repository.calls.last == .release(claimedAt: "now", saving: true))
        #expect(coordinator.state == .ended(byServer: false, reason: nil))
    }

    @Test func leavingWhileAGameIsReplacedTellsWhenItStillRuns() async {
        repository.releases = [.failure(Self.offline)]
        let coordinator = makeCoordinator()
        coordinator.replace(Self.other, withRomId: 7)
        await until { hasReleased }
        await coordinator.end(saving: false)
        #expect(coordinator.state == .failed(.notReleased))
        #expect(!repository.calls.contains(.release(claimedAt: "earlier", saving: false)))
    }

    @Test func startsNothingWhileASessionIsGivenBack() async {
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        let end = Task { await coordinator.end(saving: true) }
        await until { coordinator.state == .releasing }
        #expect(!coordinator.start(romId: 8, memoryCard: nil))
        await end.value
        #expect(coordinator.start(romId: 8, memoryCard: nil))
        await coordinator.end(saving: true)
    }

    /// The closing screen and the way into the background can both ask for it.
    @Test func everyCallReturnsOnlyAfterTheRelease() async {
        repository.releases = [.failure(Self.timeout), .success(())]
        let clock = FakeClock(stopsAfter: 0, exceptFor: [.seconds(1)])
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()

        let first = Task { await coordinator.end(saving: true) }
        await until { coordinator.state == .releasing }
        await coordinator.end(saving: true)

        #expect(coordinator.state == .ended(byServer: false, reason: nil))
        await first.value
    }

    @Test func endingAfterAFailureWaitsForItsRelease() async {
        repository.statuses = [.failure(StreamingError.invalidRoomAddress)]
        repository.releases = [.failure(Self.timeout), .success(())]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        await coordinator.end(saving: true)
        #expect(repository.calls.filter { $0 == .release(claimedAt: "now", saving: true) }.count == 2)
    }

    @Test func aGameJustEndedDoesNotBlockTheNextStart() async {
        let clock = FakeClock(stopsAfter: 0, exceptFor: [.seconds(3)])
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()
        await coordinator.end(saving: true)

        let ended = RunningStream(session: Fake.session, romName: "Game")
        repository.claims = [
            .failure(StreamingError.alreadyPlaying(ended)), .failure(StreamingError.busy), .success(Self.other.session),
        ]
        coordinator.start(romId: 8, memoryCard: nil)
        await until { coordinator.state == .ready(Fake.room) }
        #expect(repository.calls.last(where: { if case .claim = $0 { true } else { false } }) == .claim(romId: 8, memoryCard: nil))
        await coordinator.end(saving: true)
    }

    @Test func triesAgainToRelease() async {
        repository.releases = [.failure(Self.timeout), .failure(Self.timeout), .success(())]
        let clock = FakeClock(stopsAfter: 0, exceptFor: [.seconds(1), .seconds(3)])
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()
        await coordinator.end(saving: true)
        #expect(coordinator.state == .ended(byServer: false, reason: nil))
    }

    @Test func tellsWhenTheServerCouldNotBeTold() async {
        repository.releases = [.failure(Self.offline)]
        let clock = FakeClock(stopsAfter: 0, exceptFor: [.seconds(1), .seconds(3)])
        let coordinator = makeCoordinator(clock)
        coordinator.start(romId: 7, memoryCard: nil)
        await clock.waitUntilStopped()
        await coordinator.end(saving: true)
        #expect(coordinator.state == .failed(.notReleased))
        #expect(repository.calls.filter { $0 == .release(claimedAt: "now", saving: true) }.count == 3)

        repository.releases = [.success(())]
        await coordinator.end(saving: false)
        #expect(repository.calls.last == .release(claimedAt: "now", saving: false))
        #expect(coordinator.state == .ended(byServer: false, reason: nil))
    }

    @Test func aSessionThatCouldNotBeGivenBackIsOfferedAgain() async {
        repository.releases = [.failure(Self.offline)]
        let coordinator = makeCoordinator()
        coordinator.replace(Self.other, withRomId: 7)
        await over(coordinator)
        repository.claims = [.failure(StreamingError.alreadyPlaying(Self.other))]
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        #expect(coordinator.state == .failed(.alreadyPlaying(Self.other)))
    }

    // MARK: - A game that still runs

    @Test func continuesARunningGame() async {
        let clock = FakeClock(stopsAfter: 0)
        let coordinator = makeCoordinator(clock)
        coordinator.continuePlaying(Self.other)
        await clock.waitUntilStopped()
        #expect(coordinator.state == .ready(Fake.room))
        await coordinator.end(saving: true)
        #expect(repository.calls == [.status, .heartbeat, .release(claimedAt: "earlier", saving: true)])
    }

    @Test func endingWhileAContinuedGameLaunchesReleasesIt() async {
        repository.statuses = [.success(.launching(isUnpacking: true))]
        let clock = FakeClock(stopsAfter: 0)
        let coordinator = makeCoordinator(clock)
        coordinator.continuePlaying(Self.other)
        await clock.waitUntilStopped()
        await coordinator.end(saving: true)
        #expect(repository.calls.last == .release(claimedAt: "earlier", saving: true))
    }

    @Test func aContinuedGameThatIsOverIsNoFailedLaunch() async {
        repository.statuses = [.success(.ended(reason: nil))]
        let coordinator = makeCoordinator()
        coordinator.continuePlaying(Self.other)
        await over(coordinator)
        #expect(coordinator.state == .ended(byServer: true, reason: nil))
    }

    /// It may run fine on another device, only opening it here failed.
    @Test func doesNotEndARunningGameItCannotOpen() async {
        repository.statuses = [.failure(StreamingError.invalidRoomAddress)]
        let coordinator = makeCoordinator()
        coordinator.continuePlaying(Self.other)
        await over(coordinator)
        await coordinator.end(saving: true)
        #expect(coordinator.state == .failed(.invalidRoomAddress))
        #expect(!hasReleased)
    }

    /// The server answers a release before it stops reporting the session.
    @Test func replacesARunningGame() async {
        repository.claims = [
            .failure(StreamingError.alreadyPlaying(Self.other)), .failure(StreamingError.savingPreviousGame), .success(Fake.session),
        ]
        let clock = FakeClock(stopsAfter: 2)
        let coordinator = makeCoordinator(clock)
        coordinator.replace(Self.other, withRomId: 7)
        await clock.waitUntilStopped()
        #expect(coordinator.state == .ready(Fake.room))
        #expect(repository.calls.first == .release(claimedAt: "earlier", saving: true))
    }

    /// The older one is given back in between, the server still reports the newer one.
    @Test func replacesARunningGameWhileAnOlderOneIsLeft() async {
        repository.statuses = [.failure(StreamingError.invalidRoomAddress), .success(.ready(Fake.room))]
        repository.releases = [.failure(Self.offline)]
        let coordinator = makeCoordinator()
        coordinator.start(romId: 7, memoryCard: nil)
        await over(coordinator)
        await coordinator.end(saving: true)
        repository.releases = [.success(())]
        repository.claims = [.failure(StreamingError.alreadyPlaying(Self.other)), .success(Fake.session)]
        coordinator.replace(Self.other, withRomId: 8)
        await until { coordinator.state == .ready(Fake.room) || coordinator.state == .failed(.alreadyPlaying(Self.other)) }
        #expect(coordinator.state == .ready(Fake.room))
        await coordinator.end(saving: true)
    }

    @Test func doesNotStartWhenTheRunningGameCannotBeEnded() async {
        repository.releases = [.failure(Self.offline)]
        let coordinator = makeCoordinator()
        coordinator.replace(Self.other, withRomId: 7)
        await over(coordinator)
        #expect(coordinator.state == .failed(.unreachable))
        #expect(!repository.calls.contains(.claim(romId: 7, memoryCard: nil)))
    }

    // MARK: - Helpers

    private var hasReleased: Bool {
        repository.calls.contains { if case .release = $0 { true } else { false } }
    }

    /// - Parameter limitPasses: Whether everything takes longer than the player should wait.
    private func makeCoordinator(
        _ clock: FakeClock = FakeClock(stopsAfter: .max), limitPasses: Bool = false,
        now: @escaping @Sendable () -> SuspendingClock.Instant = { SuspendingClock().now }
    ) -> StreamingSessionCoordinator {
        StreamingSessionCoordinator(
            repository: repository, sleep: { try await clock.sleep($0) },
            waitForLimit: { _ in try await Task.sleep(for: limitPasses ? .milliseconds(20) : .seconds(3600)) }, now: now
        )
    }

    private func over(_ coordinator: StreamingSessionCoordinator) async {
        await until {
            switch coordinator.state {
            case .ended, .failed: true
            default: false
            }
        }
    }

    private func until(_ condition: () -> Bool) async {
        while !condition(), !Task.isCancelled { await Task.yield() }
    }
}

private nonisolated final class FakeTime: Sendable {
    private let instant = OSAllocatedUnfairLock(initialState: SuspendingClock().now)

    var now: @Sendable () -> SuspendingClock.Instant { { self.instant.withLock { $0 } } }
    func pass(_ duration: Duration) { instant.withLock { $0 += duration } }
}

/// Lets every sleep pass at once until it stops, from then on they last until
/// they are cancelled.
private nonisolated final class FakeClock: Sendable {
    private struct State {
        var sleeps: [Duration] = []
        var remaining: Int
    }

    private let state: OSAllocatedUnfairLock<State>
    private let exceptions: Set<Duration>

    init(stopsAfter count: Int, exceptFor exceptions: Set<Duration> = []) {
        state = OSAllocatedUnfairLock(initialState: State(remaining: count))
        self.exceptions = exceptions
    }

    var sleeps: [Duration] { state.withLock { $0.sleeps } }

    func sleep(_ duration: Duration) async throws {
        let passes = state.withLock {
            $0.sleeps.append(duration)
            if exceptions.contains(duration) { return true }
            $0.remaining -= 1
            return $0.remaining >= 0
        }
        if passes {
            await Task.yield()
            try Task.checkCancellation()
        } else {
            try await Task.sleep(for: .seconds(3600))
        }
    }

    func waitUntilStopped() async {
        while state.withLock({ $0.remaining >= 0 }), !Task.isCancelled { await Task.yield() }
    }
}
