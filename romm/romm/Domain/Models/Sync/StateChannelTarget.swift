import Foundation

/// What resolving a ROM's state channel comes down to: the file id save
/// states sync against, and the channel already holding them, if the server
/// has one yet.
struct StateChannelTarget: Equatable {
    let romFileId: Int
    let channel: ChannelSchema?
}

/// Thrown when a ROM has no file save states could sync against.
enum SnapshotSyncError: Error, LocalizedError, Equatable {
    case noSyncFile(romId: Int)

    var errorDescription: String? {
        switch self {
        case .noSyncFile(let romId):
            return "ROM \(romId) has no file to sync save states against."
        }
    }
}
