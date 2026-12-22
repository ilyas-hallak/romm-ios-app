import Foundation

/// Body for `POST /api/play-sessions`, RomM 4.9+. At most 100 sessions.
struct PlaySessionIngestRequest: Codable {
    let deviceId: String
    let sessions: [PlaySessionEntry]

    enum CodingKeys: String, CodingKey {
        case deviceId = "device_id"
        case sessions
    }
}

struct PlaySessionEntry: Codable {
    let romId: Int
    let startTime: String
    let endTime: String
    let durationMs: Int

    init(_ session: PlaySession) {
        romId = session.romId
        startTime = session.startTime.formatted(.iso8601)
        endTime = session.endTime.formatted(.iso8601)
        durationMs = session.durationMs
    }

    enum CodingKeys: String, CodingKey {
        case romId = "rom_id"
        case startTime = "start_time"
        case endTime = "end_time"
        case durationMs = "duration_ms"
    }
}

struct PlaySessionIngestResponse: Codable {
    struct Result: Codable {
        /// Position in the request.
        let index: Int
        /// One of `created | duplicate | error`.
        let status: String
    }

    let results: [Result]
}
