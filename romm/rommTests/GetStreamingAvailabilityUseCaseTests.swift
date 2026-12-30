import Foundation
import Testing
@testable import romm

@MainActor
struct GetStreamingAvailabilityUseCaseTests {
    private static let ps2 = StreamingAvailability(
        platforms: ["ps2": .init(emulator: "pcsx2", supportsMemoryCards: true, supportsLiveStates: false)]
    )
    private let repository = FakeStreamingSessionRepository()

    @Test func asksTheServerOnce() async {
        repository.availabilities = [.success(Self.ps2)]
        let useCase = GetStreamingAvailabilityUseCase(repository: repository, account: { "a" })
        async let first = useCase.execute()
        async let second = useCase.execute()
        #expect(await [first, second] == [Self.ps2, Self.ps2])
        #expect(await useCase.execute() == Self.ps2)
        #expect(repository.calls == [.availability])
    }

    @Test func asksAgainAfterAFailure() async {
        repository.availabilities = [.failure(URLError(.timedOut)), .success(Self.ps2)]
        let useCase = GetStreamingAvailabilityUseCase(repository: repository, account: { "a" })
        #expect(await useCase.execute() == .unavailable)
        #expect(await useCase.execute() == Self.ps2)
    }

    @Test func asksAgainForAnotherAccount() async {
        repository.availabilities = [.success(Self.ps2), .success(.unavailable)]
        var account = "a"
        let useCase = GetStreamingAvailabilityUseCase(repository: repository, account: { account })
        #expect(await useCase.execute() == Self.ps2)
        account = "b"
        #expect(await useCase.execute() == .unavailable)
    }
}
