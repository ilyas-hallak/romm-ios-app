import Foundation
import Synchronization

extension Notification.Name {
    /// Posted whenever the server address or the stored credentials change.
    static let credentialsDidChange = Notification.Name("credentialsDidChange")
}

/// What a cover request needs to reach the active server. Built from the token
/// provider on the main actor and handed to Kingfisher's own queue as a value,
/// so a cover download never touches main actor state or waits for it.
nonisolated struct CoverAuth: Sendable, Equatable {
    let serverURL: String
    let knownServerURLs: [String]
    /// The full `Authorization` header value, `nil` when there are no credentials.
    let authorization: String?

    func authorize(_ request: URLRequest) -> URLRequest {
        var authorized = request
        // Covers loaded before an endpoint switch still point at the old address; rebase
        // the request onto the active one so it actually reaches a live host.
        if let requestURL = authorized.url {
            authorized.url = ServerURLRebaser.rebase(
                requestURL,
                activeBaseURL: serverURL,
                knownBaseURLs: knownServerURLs
            )
        }
        guard let authorization,
              let serverHost = URL(string: serverURL)?.host,
              authorized.url?.host == serverHost else { return authorized }
        authorized.setValue(authorization, forHTTPHeaderField: "Authorization")
        return authorized
    }
}

extension CoverAuth {
    @MainActor
    static func current(from tokenProvider: PTokenProvider) -> CoverAuth? {
        guard let serverURL = tokenProvider.getServerURL() else { return nil }
        return CoverAuth(
            serverURL: serverURL,
            knownServerURLs: tokenProvider.getKnownServerURLs(),
            authorization: authorizationHeader(from: tokenProvider)
        )
    }

    @MainActor
    private static func authorizationHeader(from tokenProvider: PTokenProvider) -> String? {
        switch tokenProvider.getAuthMethod() {
        case .clientToken, .deviceFlow:
            return tokenProvider.getClientToken().map { "Bearer \($0)" }
        case .classic:
            guard let username = tokenProvider.getUsername(),
                  let password = tokenProvider.getPassword(),
                  let data = "\(username):\(password)".data(using: .utf8) else { return nil }
            return "Basic \(data.base64EncodedString())"
        }
    }
}

/// The current `CoverAuth`, written on the main actor and read from any thread.
nonisolated final class CoverAuthStore: Sendable {
    private let state = Mutex<CoverAuth?>(nil)

    var current: CoverAuth? {
        state.withLock { $0 }
    }

    func update(_ auth: CoverAuth?) {
        state.withLock { $0 = auth }
    }
}
