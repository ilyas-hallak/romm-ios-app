import Foundation
import WebKit

extension WKWebsiteDataStore {
    /// Kept open: on iOS 26 a storage that is let go and opened again in the
    /// same run can come back without its cookies, so without the sign-in.
    private static var opened: [UUID: WKWebsiteDataStore] = [:]

    static func webPlayer(_ storage: WebPlayerStorage) -> WKWebsiteDataStore {
        switch storage {
        case .shared: return .default()
        case .account(let id):
            let store = opened[id] ?? WKWebsiteDataStore(forIdentifier: id)
            opened[id] = store
            return store
        case .temporary: return .nonPersistent()
        }
    }

    /// Removes what can be downloaded again. The sign-in stays, and so do saves
    /// the web player has not uploaded yet, which are in databases too.
    func clearWebPlayerCache(serverURL: URL) async {
        let kept: Set<String> = [
            WKWebsiteDataTypeCookies, WKWebsiteDataTypeLocalStorage, WKWebsiteDataTypeIndexedDBDatabases
        ]
        await removeData(ofTypes: Self.allWebsiteDataTypes().subtracting(kept), modifiedSince: .distantPast)

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = self
        let webView = WKWebView(frame: .zero, configuration: configuration)
        // An empty page of the server is enough to reach its databases.
        webView.loadHTMLString("", baseURL: serverURL)
        while webView.isLoading, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }
        _ = try? await webView.callAsyncJavaScript("""
            const caches = ['EmulatorJS-roms', 'EmulatorJS-bios', 'EmulatorJS-core', 'EmulatorJS-Cache'];
            await Promise.all(caches.map(name => new Promise(resolve => {
                const request = indexedDB.deleteDatabase(name);
                request.onsuccess = request.onerror = request.onblocked = resolve;
            })));
            """, contentWorld: .page)
    }
}
