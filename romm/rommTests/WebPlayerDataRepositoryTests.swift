import Foundation
import Testing
import WebKit
@testable import romm

/// Runs against real WebKit storage, kept in memory.
@MainActor
struct WebPlayerDataRepositoryTests {
    private let servers = ["http://home.example", "http://friend.example"]

    @Test func deletesTheSavesOfEveryServerButKeepsSignInAndSettings() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        let repository = WebPlayerDataRepository(dataStore: store)
        #expect(await !repository.hasData())
        for server in servers { try await play(on: server, in: store) }
        #expect(await repository.hasData())

        await repository.deleteAll()

        #expect(await !repository.hasData())
        for server in servers {
            let left = try await run(
                "return [(await indexedDB.databases()).length, localStorage.getItem('setting')]", on: server, in: store
            )
            #expect(left as? [AnyHashable] == [0, "kept"])
        }
        #expect(await store.httpCookieStore.allCookies().map(\.domain).sorted() == ["friend.example", "home.example"])
    }

    /// What a session in RomM's web player leaves behind.
    private func play(on server: String, in store: WKWebsiteDataStore) async throws {
        let host = try #require(URL(string: server)?.host())
        let cookie = try #require(HTTPCookie(properties: [
            .name: "romm_session", .value: "session", .path: "/", .domain: host,
            .expires: Date(timeIntervalSinceNow: 3_600)
        ]))
        await store.httpCookieStore.setCookie(cookie)
        _ = try await run("""
            localStorage.setItem('setting', 'kept');
            await new Promise((resolve, reject) => {
                const request = indexedDB.open('romm-player', 6);
                request.onupgradeneeded = () => request.result.createObjectStore('pending-assets', { keyPath: 'id' });
                request.onerror = () => reject(request.error);
                request.onsuccess = () => {
                    const transaction = request.result.transaction('pending-assets', 'readwrite');
                    transaction.objectStore('pending-assets').put({ id: '7:a', kind: 'save' });
                    transaction.oncomplete = () => { request.result.close(); resolve(); };
                };
            });
            return true;
            """, on: server, in: store)
    }

    private func run(_ script: String, on server: String, in store: WKWebsiteDataStore) async throws -> Any? {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.loadHTMLString("<html></html>", baseURL: URL(string: server))
        while webView.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        return try await webView.callAsyncJavaScript(script, contentWorld: .page)
    }
}
