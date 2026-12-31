import Foundation
import Testing
@testable import romm

/// Nothing listens on this port, the connection is refused right away.
@MainActor
struct UnreachableServerTests {
    @Test(.timeLimit(.minutes(1)))
    func aRequestFailsInsteadOfWaitingForTheServer() async throws {
        let tokenProvider = FakeTokenProvider()
        tokenProvider.serverURL = "http://127.0.0.1:59199"
        tokenProvider.password = "password"
        let client = RommAPIClient(tokenProvider: tokenProvider)

        let error = await #expect(throws: APIClientError.self) {
            _ = try await client.makeRequest(path: "/api/saves", method: .get)
        }
        guard case .networkError(let cause) = error else {
            Issue.record("Not a network error: \(String(describing: error))")
            return
        }
        #expect((cause as? URLError)?.code == .cannotConnectToHost)
    }
}
