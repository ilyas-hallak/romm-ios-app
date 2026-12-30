import Foundation

/// The size a stream asks the server for.
nonisolated enum StreamQuality: String, CaseIterable, Identifiable, Sendable {
    /// Enough for the consoles streamed, which draw about 480 lines themselves,
    /// and the easiest on the network.
    case standard
    case high
    case fullHD

    var id: String { rawValue }

    var height: Int {
        switch self {
        case .standard: 540
        case .high: 720
        case .fullHD: 1080
        }
    }

    var width: Int { height * 16 / 9 }
}
