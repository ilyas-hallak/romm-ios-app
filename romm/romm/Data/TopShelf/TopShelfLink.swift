import Foundation

/// `romm://play/<romId>`, what a Top Shelf item opens to start its game.
nonisolated enum TopShelfLink {
    private static let scheme = "romm"
    private static let host = "play"

    static func play(romId: Int) -> URL {
        URL(string: "\(scheme)://\(host)/\(romId)")!
    }

    static func romId(from url: URL) -> Int? {
        guard url.scheme == scheme, url.host == host else { return nil }
        return Int(url.lastPathComponent)
    }
}
