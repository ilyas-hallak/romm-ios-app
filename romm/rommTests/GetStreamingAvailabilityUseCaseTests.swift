import Foundation
import Testing
@testable import romm

@MainActor
struct GetStreamingAvailabilityUseCaseTests {
    private static let ps2 = StreamingAvailability(
        platforms: ["ps2": .init(emulator: "pcsx2", supportsMemoryCards: true, supportsLiveStates: false)]
    )
    private let repository = FakeStreamingSessionRepository()
    private let heartbeat = FakeHeartbeatRepository()

    private func makeUseCase(account: @escaping () -> String?) -> GetStreamingAvailabilityUseCase {
        GetStreamingAvailabilityUseCase(repository: repository, heartbeatRepository: heartbeat, account: account)
    }

    @Test func asksTheServerOnce() async {
        repository.availabilities = [.success(Self.ps2)]
        let useCase = makeUseCase(account: { "a" })
        async let first = useCase.execute()
        async let second = useCase.execute()
        #expect(await [first, second] == [Self.ps2, Self.ps2])
        #expect(await useCase.execute() == Self.ps2)
        #expect(repository.calls == [.availability])
    }

    @Test func asksAgainAfterAFailure() async {
        repository.availabilities = [.failure(URLError(.timedOut)), .success(Self.ps2)]
        let useCase = makeUseCase(account: { "a" })
        #expect(await useCase.execute() == .unavailable)
        #expect(await useCase.execute() == Self.ps2)
    }

    @Test func asksAgainForAnotherAccount() async {
        repository.availabilities = [.success(Self.ps2), .success(.unavailable)]
        var account = "a"
        let useCase = makeUseCase(account: { account })
        #expect(await useCase.execute() == Self.ps2)
        account = "b"
        #expect(await useCase.execute() == .unavailable)
    }

    @Test func asksAgainAfterLogOutEvenForTheSameAccountName() async {
        repository.availabilities = [.success(.unavailable), .success(Self.ps2)]
        let useCase = makeUseCase(account: { "Apple TV" })
        #expect(await useCase.execute() == .unavailable)
        useCase.reset()
        #expect(await useCase.execute() == Self.ps2)
    }

    @Test func asksAgainAfterAServerUpdate() async {
        repository.availabilities = [.success(.unavailable), .success(Self.ps2)]
        heartbeat.cachedVersion = "5.4.0"
        let useCase = makeUseCase(account: { "a" })
        #expect(await useCase.execute() == .unavailable)
        heartbeat.cachedVersion = "5.5.0"
        #expect(await useCase.execute() == Self.ps2)
    }
}
