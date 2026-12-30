import Foundation

// Shapes of `/api/streaming` as RomM 5.5 serves them. Only the fields the app reads.

struct StreamingConfigSchema: Codable {
    struct Container: Codable {
        let platform: String
        let emulator: String
        let supports_memory_cards: Bool
        let supports_live_states: Bool
    }

    let enabled: Bool
    let containers: [Container]
}

struct StreamingClaimRequest: Codable {
    let rom_id: Int
    /// "adopt" or "discard", left out unless the server asked.
    let card_import: String?
}

struct StreamingClaimSchema: Codable {
    let platform: String
    let container: String
    let claimed_at: String
}

struct StreamingStatusSchema: Codable {
    struct Termination: Codable {
        let reason: String?
    }

    let status: String
    let extraction_phase: String?
    let host: String?
    let termination: Termination?
}

/// FastAPI wraps every error body in `detail`.
struct StreamingErrorSchema<Detail: Codable>: Codable {
    let detail: Detail
}

struct StreamingBusySchema: Codable {
    let draining: Bool?
    let rom_name: String?
    let claimed_at: String?
}

struct StreamingMemoryCardSchema: Codable {
    struct Summary: Codable {
        let file_count: Int
        let total_bytes: Int
        let game_codes: [String]
    }

    let summary: Summary?
}
