import Foundation
import Testing
import WebKit
@testable import romm

@MainActor
struct WebPlayerStorageTests {
    private let home = "https://home.example"
    private let homeURL = URL(string: "https://home.example")!

    // MARK: - Which storage an account gets

    @Test func everyAccountHasItsOwnAndGetsItBack() async throws {
        let device = try TestDevice()
        let session = StubSession(.nobody)
        device.signIn(to: home, as: 1)
        let anna = await storage(on: device, session)
        device.signIn(to: home, as: 2)
        let ben = await storage(on: device, session)
        device.signIn(to: home, as: 1)

        #expect(anna != ben)
        #expect(anna != .shared && ben != .shared)
        #expect(await storage(on: device, session) == anna)
    }

    @Test func theOldStorageStaysWithTheUserSignedInThere() async throws {
        let device = try TestDevice()
        let session = StubSession(.user(id: 1))
        device.signIn(to: home, as: 2)
        #expect(await storage(on: device, session) != .shared)
        device.signIn(to: home, as: 1)
        #expect(await storage(on: device, session) == .shared)

        device.relaunch()
        device.signIn(to: home, as: 1)
        session.user = .user(id: 2)
        #expect(await storage(on: device, session) == .shared)
        #expect(session.timesAsked == 2)
    }

    /// Going on without the answer could leave saves behind in a storage the
    /// account does not use later on.
    @Test func waitsForTheAnswerAndThenSticksToIt() async throws {
        let device = try TestDevice()
        let session = StubSession(.unknown)
        device.signIn(to: home, as: 1)
        #expect(await storage(on: device, session) == nil)
        session.user = .nobody
        let first = await storage(on: device, session)
        #expect(first != nil && first != .shared)
        session.user = .user(id: 1)
        #expect(await storage(on: device, session) == first)
    }

    @Test func anAccountWithoutAUserIdKeepsItsStorageOnceItHasOne() async throws {
        let device = try TestDevice()
        let session = StubSession(.user(id: 1))
        device.serverData.activate(.unnamed, serverId: nil, urls: [home], signInAt: Date(), isSettled: true)
        let first = await storage(on: device, session)
        let id = try #require(device.serverData.currentAccountId)
        device.serverData.claim(accountId: id, userId: 1, name: "anna")
        #expect(first != .shared)
        #expect(await storage(on: device, session) == first)
    }

    @Test func nothingIsKeptWhileTheAccountIsAGuess() async throws {
        let device = try TestDevice()
        let session = StubSession(.user(id: 1))
        device.signIn(to: home, as: 1, isSettled: false)
        #expect(await storage(on: device, session) == .temporary)
        #expect(session.timesAsked == 0)
    }

    @Test func anAnswerForThePreviousAccountIsNotFiled() async throws {
        let device = try TestDevice()
        device.signIn(to: home, as: 1)
        let session = StubSession(.user(id: 1))
        session.whileAsked = { device.signIn(to: home, as: 2) }
        #expect(await storage(on: device, session) == nil)
        #expect(device.serverData.currentAccount?.ownsSharedWebStorage == nil)
    }

    // MARK: - What is in it

    @Test func signInAndSavesStayInTheStorageOfTheirAccount() async throws {
        let anna = UUID(), ben = UUID()
        try await play(in: .webPlayer(.account(anna)))

        #expect(try await databases(in: .webPlayer(.account(ben))).isEmpty)
        #expect(await WKWebsiteDataStore.webPlayer(.account(ben)).httpCookieStore.allCookies().isEmpty)
        #expect(try await databases(in: .webPlayer(.account(anna))) == ["/data/saves", "EmulatorJS-core", "romm-player"])
        #expect(await WKWebsiteDataStore.webPlayer(.account(anna)).httpCookieStore.allCookies().map(\.name) == ["romm_session"])

        for id in [anna, ben] {
            let store = WKWebsiteDataStore(forIdentifier: id)
            await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
        }
    }

    @Test func clearingTheCacheKeepsSignInAndSaves() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        try await play(in: store)

        await store.clearWebPlayerCache(serverURL: homeURL)

        #expect(try await databases(in: store) == ["/data/saves", "romm-player"])
        #expect(await store.httpCookieStore.allCookies().map(\.name) == ["romm_session"])
    }

    @Test(arguments: [
        (#"{"id": 3, "username": "anna"}"#, 200, WebPlayerUser.user(id: 3)),
        ("null", 200, .nobody),
        (#"{"detail": "Not authenticated"}"#, 401, .nobody),
        ("Sign in to continue", 200, .nobody),
        ("Bad Gateway", 502, .unknown),
        ("", nil, .unknown)
    ] as [(String, Int?, WebPlayerUser)])
    func readsWhoIsSignedIn(answer: String, status: Int?, user: WebPlayerUser) {
        #expect(WebPlayerSession.user(in: answer, status: status) == user)
    }

    // MARK: - Helpers

    private func storage(on device: TestDevice, _ session: StubSession) async -> WebPlayerStorage? {
        await GetWebPlayerStorageUseCase(serverData: device.serverData, session: session).execute(serverURL: homeURL)
    }

    /// What a session in RomM's web player leaves behind.
    private func play(in store: WKWebsiteDataStore) async throws {
        let cookie = try #require(HTTPCookie(properties: [
            .name: "romm_session", .value: "anna", .path: "/", .domain: "home.example",
            .expires: Date(timeIntervalSinceNow: 3_600)
        ]))
        await store.httpCookieStore.setCookie(cookie)
        _ = try await run("""
            for (const name of ['romm-player', '/data/saves', 'EmulatorJS-core']) {
                await new Promise((resolve, reject) => {
                    const request = indexedDB.open(name, 1);
                    request.onupgradeneeded = () => request.result.createObjectStore('data');
                    request.onerror = () => reject(request.error);
                    request.onsuccess = () => { request.result.close(); resolve(); };
                });
            }
            return true;
            """, in: store)
    }

    private func databases(in store: WKWebsiteDataStore) async throws -> [String] {
        let names = try await run("return (await indexedDB.databases()).map(entry => entry.name).sort()", in: store)
        return try #require(names as? [String])
    }

    private func run(_ script: String, in store: WKWebsiteDataStore) async throws -> Any? {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.loadHTMLString("", baseURL: homeURL)
        while webView.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        return try await webView.callAsyncJavaScript(script, contentWorld: .page)
    }
}

@MainActor
private final class StubSession: PWebPlayerSession {
    var user: WebPlayerUser
    var whileAsked: () -> Void = {}
    private(set) var timesAsked = 0

    init(_ user: WebPlayerUser) { self.user = user }

    func sharedStorageUser(serverURL: URL) async -> WebPlayerUser {
        timesAsked += 1
        whileAsked()
        return user
    }
}
