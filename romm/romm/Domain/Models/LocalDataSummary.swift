import Foundation

/// What this device holds locally, shown before logging out.
struct LocalDataSummary: Equatable {
    var downloadedROMCount = 0
    var downloadedBytes: Int64 = 0
    /// Games of any account with a battery save or save state that may not be
    /// on the server.
    var gamesWithUnsyncedSaves = 0
    /// Those of them that belong to another server or account.
    var unsyncedGamesOfOthers = 0
    /// Whether another server or account has saves here at all.
    var hasSavesOfOthers = false
    /// Any saves in the app's own files, synced or not.
    var hasSaves = false
    /// Whether the web player has stored something, see `PWebPlayerDataRepository`.
    var hasWebPlayerData = false

    var hasDownloads: Bool { downloadedROMCount > 0 }
    var hasAnythingToDelete: Bool { hasDownloads || hasSaves || hasWebPlayerData }
}
