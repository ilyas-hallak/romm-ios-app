import Foundation

/// What a sync would do, worked out without doing any of it.
///
/// Overwriting a save is close to unrepairable, so syncing shows this first.
struct SyncPreview {
    /// This app's registered device on the server.
    let deviceId: String
    /// How many battery saves this device reported.
    let reportedSaveCount: Int
    /// Every operation the server planned, ours and other devices' alike.
    let operations: [SyncPreviewOperation]
    /// The sync session negotiate opened, closed out via `CompleteSyncSessionUseCase`
    /// once the plan has actually been run. Nil for a server too old to open one.
    ///
    /// `var` rather than `let`: a `let` with an inline default is dropped from
    /// the synthesized memberwise init entirely, which would make it
    /// impossible to ever pass a real value in.
    var sessionId: String? = nil

    var uploads: [SyncPreviewOperation] { operations.filter { $0.direction == .upload } }
    var downloads: [SyncPreviewOperation] { operations.filter { $0.direction == .download } }
    var conflicts: [SyncPreviewOperation] { operations.filter { $0.direction == .conflict } }

    /// True when server and device already agree and syncing would do nothing.
    var isUpToDate: Bool { uploads.isEmpty && downloads.isEmpty && conflicts.isEmpty }
}

/// A single planned change, flattened from the server's operation list.
struct SyncPreviewOperation: Identifiable, Equatable {
    enum Direction: Equatable {
        /// The device holds a save the server does not have, or a newer one.
        case upload
        /// The server holds a save this device does not have, or a newer one.
        case download
        /// Both sides changed since the last sync and neither can be preferred.
        case conflict
        /// Already in agreement.
        case noOp
    }

    let id = UUID()
    let romId: Int
    let direction: Direction
    /// The server's name for the file, which is not the local one: a slotted
    /// save carries a datetime tag the server applies on upload.
    let serverFileName: String?
    let slot: String?
    let emulator: String?
    /// The server's own wording, shown as-is so a surprising plan can be traced
    /// back to it.
    let reason: String?
    let serverUpdatedAt: Date?
    /// The save row this operation is about. Downloads resolve against this,
    /// not the file name, since two saves of the same ROM can share a name.
    ///
    /// `var` rather than `let`: a `let` with an inline default is dropped from
    /// the synthesized memberwise init entirely, which would make it
    /// impossible to ever pass a real value in.
    var saveId: Int? = nil
    /// The server's content hash for this save, already known from the plan so
    /// a download never has to be refetched just to compare it.
    var serverContentHash: String? = nil
    /// A download that settles a conflict: the save here was already synced, so
    /// the server's takes its place whatever the dates say.
    var replacesSyncedSave = false

    static func == (lhs: SyncPreviewOperation, rhs: SyncPreviewOperation) -> Bool {
        lhs.id == rhs.id
    }
}

/// Why a preview could not be produced. Each case is a state the sync screen
/// has to explain rather than a failure to report as an error.
enum SyncPreviewError: Error, LocalizedError, Equatable {
    /// No server configured, or the user is not signed in.
    case notConnected
    /// The server predates the sync API (RomM 4.9).
    case serverTooOld(version: String)
    /// The version could not be established. Apart from `serverTooOld`, which
    /// is a verdict: this one asks the user to reconnect.
    case serverVersionUnknown
    /// Registration was refused, so there is no device to negotiate for.
    case deviceRegistrationFailed
    /// Negotiation itself failed.
    case negotiationFailed(String)
    /// It is not known whether this game's saves belong to this server.
    case notAssigned

    var errorDescription: String? {
        switch self {
        case .notConnected:
            return String(localized: "Connect to a RomM server to sync saves.")
        case .serverTooOld(let version):
            return String(localized: "This server runs RomM \(version), which is too old to sync saves. RomM 4.9 or newer is required.")
        case .serverVersionUnknown:
            return String(localized: "Could not tell which RomM version this server runs. Reconnect to it and try again.")
        case .deviceRegistrationFailed:
            return String(localized: "This device could not be registered with the server.")
        case .negotiationFailed(let message):
            return message
        case .notAssigned:
            return String(localized: "It is not clear yet whether this game's saves belong to this server. You can assign them under Save Sync.")
        }
    }
}
