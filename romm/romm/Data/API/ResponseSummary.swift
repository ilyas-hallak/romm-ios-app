import Foundation

/// Describes a server response for the log without any of its values, which
/// can hold user names or email addresses that no redaction rule recognises.
nonisolated enum ResponseSummary {
    private static let maxKeys = 40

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
