import Foundation
import Testing
@testable import romm

private struct ClassicTokenProvider: PTokenProvider {
    let serverURL: String

    func getAuthToken() -> String? { nil }
    func getServerURL() -> String? { serverURL }
    func getKnownServerURLs() -> [String] { [serverURL, "https://old.example.com"] }
    func getUsername() -> String? { "ilyas" }
    func getPassword() -> String? { "secret" }
    func isConfigured() -> Bool { true }
    func getAuthMethod() -> AuthMethod { .classic }
    func getClientToken() -> String? { nil }
    func getClientTokenInfo() -> ClientTokenInfo? { nil }
    func hasScope(_ scope: String) -> Bool { true }
    var availableScopes: [String]? { nil }
}

@MainActor
struct CoverAuthTests {
    private let auth = CoverAuth(
        serverURL: "https://romm.example.com",
        knownServerURLs: ["https://romm.example.com", "https://old.example.com"],
        authorization: "Bearer rmm_token"
    )

    private func request(_ url: String) -> URLRequest {
        URLRequest(url: URL(string: url)!)
    }

    @Test func aCoverOnTheActiveServerGetsTheHeader() {
        let authorized = auth.authorize(request("https://romm.example.com/assets/cover.png"))
        #expect(authorized.value(forHTTPHeaderField: "Authorization") == "Bearer rmm_token")
    }

    /// Covers often come from IGDB or other CDNs, the token must never go there.
    @Test func aCoverFromAnotherHostGoesOutWithoutCredentials() {
        let authorized = auth.authorize(request("https://images.igdb.com/cover.png"))
        #expect(authorized.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(authorized.url?.host == "images.igdb.com")
    }

    @Test func aCoverOnTheOldAddressIsRebasedAndAuthorized() {
        let authorized = auth.authorize(request("https://old.example.com/assets/cover.png"))
        #expect(authorized.url?.host == "romm.example.com")
        #expect(authorized.value(forHTTPHeaderField: "Authorization") == "Bearer rmm_token")
    }

    @Test func classicLoginBuildsABasicHeader() {
        let current = CoverAuth.current(from: ClassicTokenProvider(serverURL: "https://romm.example.com"))
        let expected = "Basic " + Data("ilyas:secret".utf8).base64EncodedString()
        #expect(current?.authorization == expected)
        #expect(current?.knownServerURLs == ["https://romm.example.com", "https://old.example.com"])
    }

    @Test func aClientTokenBuildsABearerHeader() {
        let current = CoverAuth.current(from: SaveSyncStubTokenProvider(serverURL: "https://romm.example.com"))
        #expect(current?.authorization == "Bearer rmm_stub_token")
    }

    /// Kingfisher reads from its own queues while a login writes on the main actor.
    @Test func theStoreHandlesReadsAndWritesFromManyThreads() async {
        let store = CoverAuthStore()
        let first = auth
        let second = CoverAuth(serverURL: "https://other.example.com", knownServerURLs: [], authorization: nil)

        await withTaskGroup(of: Void.self) { group in
            for index in 0..<200 {
                group.addTask {
                    if index.isMultiple(of: 2) {
                        store.update(index.isMultiple(of: 4) ? first : second)
                    } else {
                        let read = store.current
                        #expect(read == nil || read == first || read == second)
                    }
                }
            }
        }
        store.update(first)
        #expect(store.current == first)
        store.update(nil)
        #expect(store.current == nil)
    }
}
