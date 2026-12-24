import Foundation

/// Where the player's progress in one game is safe.
enum SaveUploadStatus: Equatable {
    case syncOff
    case notUploaded
    case onServer(Date)
    case neverSynced

    init(isSyncEnabled: Bool, hasPendingUploads: Bool, lastSync: Date?) {
        if !isSyncEnabled {
            self = .syncOff
        } else if hasPendingUploads {
            self = .notUploaded
        } else if let lastSync {
            self = .onServer(lastSync)
        } else {
            self = .neverSynced
        }
    }
}
