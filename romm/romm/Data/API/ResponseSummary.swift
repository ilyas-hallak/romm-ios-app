import Foundation

/// Describes a server response for the log without any of its values, which
/// can hold user names or email addresses that no redaction rule recognises.
nonisolated enum ResponseSummary {
    private static let maxKeys = 40

    /// Fixed texts of the server that carry no input, so they may be logged as they are.
    private static let knownMessages: Set<String> = [
        "Bad Request", "Unauthorized", "Not authenticated", "Forbidden", "Not Found", "Method Not Allowed",
        "Internal Server Error", "Bad Gateway", "Service Unavailable", "Gateway Timeout",
        "A library scan is already running",
        "A scan is already running",
        "No scan worker is listening, so the scan cannot be queued"
    ]

    /// Describes the body of an error response, `{"detail": "..."}` for RomM.
    static func describeError(_ body: String) -> String {
        let json = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any]
        let message = json?["detail"] as? String ?? body
        return knownMessages.contains(message) ? message : describe(Data(body.utf8))
    }

    static func describe(_ data: Data) -> String {
        "\(shape(of: data)), \(data.count) bytes"
    }

    private static func shape(of data: Data) -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) else {
            return "not JSON"
        }
        switch json {
        case let object as [String: Any]:
            return "object with keys \(keyList(object))"
        case let array as [Any]:
            guard let first = array.first as? [String: Any] else { return "array of \(array.count)" }
            return "array of \(array.count), first with keys \(keyList(first))"
        default:
            return "single value"
        }
    }

    /// Some responses use names or paths as keys, so only plain field names are listed.
    private static func keyList(_ object: [String: Any]) -> String {
        let fieldNames = object.keys.filter { $0.wholeMatch(of: #/[A-Za-z_]+/#) != nil }.sorted()
        let listed = fieldNames.prefix(maxKeys).joined(separator: ", ")
        let hidden = object.count - min(fieldNames.count, maxKeys)
        return hidden > 0 ? "[\(listed)] and \(hidden) more" : "[\(listed)]"
    }
}
