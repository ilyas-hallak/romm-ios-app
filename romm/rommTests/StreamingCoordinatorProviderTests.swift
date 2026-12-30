import Testing
@testable import romm

@MainActor
struct StreamingCoordinatorProviderTests {
    @Test func keepsOneCoordinatorPerAccountUntilLogOut() {
        var account = "a"
        let provider = StreamingCoordinatorProvider(account: { account }, make: { FakeStreamingSessionCoordinator() })
        let first = provider.current
        #expect(provider.current === first)

        account = "b"
        let second = provider.current
        #expect(second !== first)

        provider.reset()
        #expect(provider.current !== second)
    }
}
