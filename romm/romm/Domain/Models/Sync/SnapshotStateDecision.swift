import Foundation

/// Decides what to do about one save-state slot against a RomM 5.5 channel's
/// current snapshot.
///
/// Snapshot rows are immutable and carry their content hash, so unlike
/// `StateSyncDecision` this never needs the server's bytes or timestamps to
/// tell a real change from a touched row: the hashes alone say who changed.
enum SnapshotStateDecision {
    struct Local: Equatable {
        let modifiedAt: Date
        let contentHash: String
    }

    struct Server: Equatable {
        let contentHash: String
        /// When the snapshot holding this state was written. Only used to
        /// break a tie when both sides changed or no baseline exists yet.
        let snapshotCreatedAt: Date
    }

    enum Action: Equatable {
        case nothing
        case upload
        case download
        /// Same content on both sides, only the baseline is out of date.
        case recordBaselineOnly
    }

    static func decide(local: Local?, server: Server?, baseline: StateSyncBaseline?) -> Action {
        switch (local, server) {
        case (nil, nil):
            return .nothing
        case (nil, .some):
            return .download
        case (.some, nil):
            return .upload
        case (.some(let local), .some(let server)):
            return decideBoth(local: local, server: server, baselineHash: baseline?.contentHash)
        }
    }

    private static func decideBoth(local: Local, server: Server, baselineHash: String?) -> Action {
        if local.contentHash == server.contentHash {
            return baselineHash == server.contentHash ? .nothing : .recordBaselineOnly
        }
        guard let baselineHash else {
            return newerWins(local: local, server: server)
        }
        switch (local.contentHash != baselineHash, server.contentHash != baselineHash) {
        case (true, false): return .upload
        case (false, true): return .download
        default: return newerWins(local: local, server: server)
        }
    }

    /// Same tiebreak as the legacy path, so a two-sided change resolves the
    /// way players already know from older servers.
    private static func newerWins(local: Local, server: Server) -> Action {
        if local.modifiedAt > server.snapshotCreatedAt { return .upload }
        if server.snapshotCreatedAt > local.modifiedAt { return .download }
        return .nothing
    }
}
