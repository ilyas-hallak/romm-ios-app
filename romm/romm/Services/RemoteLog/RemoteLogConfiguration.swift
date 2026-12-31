#if REMOTE_LOGS
import Foundation

/// Where test builds send their logs. The values come from `RemoteLogs.plist`,
/// which `scripts/write-remote-logs-config.sh` puts into the app bundle.
nonisolated struct RemoteLogConfiguration: Sendable, Decodable, Equatable {
    struct Endpoint: Sendable, Decodable, Equatable {
        let host: String
        let port: Int
    }

    /// The name first, then the address to use when the name does not resolve.
    let endpoints: [Endpoint]
    let user: String
    let password: String

    static func load(from bundle: Bundle = .main) -> RemoteLogConfiguration? {
        guard let url = bundle.url(forResource: "RemoteLogs", withExtension: "plist"),
              let data = try? Data(contentsOf: url) else { return nil }
        return parse(data)
    }

    static func parse(_ data: Data) -> RemoteLogConfiguration? {
        guard let configuration = try? PropertyListDecoder().decode(Self.self, from: data),
              !configuration.endpoints.isEmpty else { return nil }
        return configuration
    }

    func request(to endpoint: Endpoint, body: Data) -> URLRequest? {
        var components = URLComponents()
        components.scheme = "http"
        components.host = endpoint.host
        components.port = endpoint.port
        components.path = "/insert/jsonline"
        components.queryItems = [
            URLQueryItem(name: "_stream_fields", value: "app,platform,build_type"),
            URLQueryItem(name: "_time_field", value: "time"),
            URLQueryItem(name: "_msg_field", value: "message")
        ]
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/stream+json", forHTTPHeaderField: "Content-Type")
        let credentials = Data("\(user):\(password)".utf8).base64EncodedString()
        request.setValue("Basic \(credentials)", forHTTPHeaderField: "Authorization")
        return request
    }
}
#endif
