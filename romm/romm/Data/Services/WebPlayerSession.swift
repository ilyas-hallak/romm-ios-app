import Foundation
import WebKit

/// Asks from inside a web view, so the answer is for the very session the web
/// player would use.
@MainActor
final class WebPlayerSession: PWebPlayerSession {
    private let dataStore: WKWebsiteDataStore
    private let timeout: Duration

    init(dataStore: WKWebsiteDataStore? = nil, timeout: Duration = .seconds(8)) {
        self.dataStore = dataStore ?? .default()
        self.timeout = timeout
    }

    func sharedStorageUser(serverURL: URL) async -> WebPlayerUser {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.load(URLRequest(
            url: serverURL.appending(path: "api/users/me"), cachePolicy: .reloadIgnoringLocalCacheData
        ))
        let deadline = ContinuousClock.now + timeout
        while webView.isLoading {
            guard ContinuousClock.now < deadline, !Task.isCancelled else {
                webView.stopLoading()
                return .unknown
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        let text = try? await webView.evaluateJavaScript("document.body.innerText") as? String
        return Self.user(in: text ?? "")
    }

    static func user(in answer: String) -> WebPlayerUser {
        guard let json = try? JSONSerialization.jsonObject(with: Data(answer.utf8), options: .fragmentsAllowed) else {
            return .unknown
        }
        if json is NSNull { return .nobody }
        guard let object = json as? [String: Any] else { return .unknown }
        if let id = object["id"] as? Int { return .user(id: id) }
        // RomM refusing the request, a proxy's error page is not JSON.
        return object["detail"] == nil ? .unknown : .nobody
    }
}
