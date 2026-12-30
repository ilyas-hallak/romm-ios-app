import Foundation
import WebKit

/// Asks from inside a web view, so the answer is for the very session the web
/// player would use.
@MainActor
final class WebPlayerSession: NSObject, PWebPlayerSession, WKNavigationDelegate {
    private let dataStore: WKWebsiteDataStore
    private let timeout: Duration
    private var status: Int?

    init(dataStore: WKWebsiteDataStore? = nil, timeout: Duration = .seconds(20)) {
        self.dataStore = dataStore ?? .default()
        self.timeout = timeout
    }

    func sharedStorageUser(serverURL: URL) async -> WebPlayerUser {
        status = nil
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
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
        return Self.user(in: text ?? "", status: status)
    }

    /// Anything but a user means nobody is signed in, the login page of a proxy
    /// for example. A failing server has not answered the question.
    static func user(in answer: String, status: Int?) -> WebPlayerUser {
        guard let status, status < 500 else { return .unknown }
        let json = try? JSONSerialization.jsonObject(with: Data(answer.utf8)) as? [String: Any]
        return (json?["id"] as? Int).map { .user(id: $0) } ?? .nobody
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse
    ) async -> WKNavigationResponsePolicy {
        status = (navigationResponse.response as? HTTPURLResponse)?.statusCode
        return .allow
    }
}
