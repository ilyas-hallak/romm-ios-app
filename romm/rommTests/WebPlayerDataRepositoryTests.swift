import Foundation
import Testing
import WebKit
@testable import romm

/// Runs against real WebKit storage.
@MainActor
struct WebPlayerDataRepositoryTests {
    private let servers = ["http://home.example", "http://friend.example"]

    @Test func deletesTheSavesOfEveryAccountAndServerButKeepsSignInAndSettings() async throws {
        let stores = [WKWebsiteDataStore.nonPersistent(), .nonPersistent()]
        let repository = WebPlayerDataRepository(dataStores: { stores })
        #expect(await !repository.hasData())
        // Only the second one, so looking at the first is not enough.
        for server in servers { try await play(on: server, in: stores[1]) }
        #expect(await repository.hasData())
        for server in servers { try await play(on: server, in: stores[0]) }

        await repository.deleteAll()

        #expect(await !repository.hasData())
        for store in stores {
            for server in servers {
                let left = try await run(
                    "return [(await indexedDB.databases()).length, localStorage.getItem('setting')]", on: server, in: store
                )
                #expect(left as? [AnyHashable] == [0, "kept"])
            }
            #expect(await store.httpCookieStore.allCookies().map(\.domain).sorted() == ["friend.example", "home.example"])
        }
    }

    @Test func findsAndClearsTheStorageOfEveryAccountWhileItIsOpen() async throws {
        let id = GetWebPlayerStorageUseCase.identifier(for: "server_test_user1")
        let store = WKWebsiteDataStore.webPlayer(.account(id))
        try await play(on: servers[0], in: store)

        let found = await WebPlayerDataRepository.allDataStores()

        #expect(found.contains { $0 === WKWebsiteDataStore.default() })
        #expect(found.contains { $0.identifier == id })

        // The app keeps the storage it played in open, and has to see it empty.
        await WebPlayerDataRepository(dataStores: { found.filter { $0.identifier == id } }).deleteAll()
        let left = try await run(
            "return [(await indexedDB.databases()).length, localStorage.getItem('setting')]", on: servers[0], in: store
        )
        #expect(left as? [AnyHashable] == [0, "kept"])
        #expect(await store.httpCookieStore.allCookies().map(\.name) == ["romm_session"])
        await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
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
