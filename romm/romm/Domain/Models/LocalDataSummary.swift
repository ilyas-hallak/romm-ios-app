import Foundation

/// What this device holds locally, shown before logging out.
struct LocalDataSummary: Equatable {
    let downloadedROMCount: Int
    let downloadedBytes: Int64
    /// Games with a battery save or save state that may not be on the server.
    let gamesWithUnsyncedSaves: Int

    var hasDownloads: Bool { downloadedROMCount > 0 }
}

/// A battery save an emulator core left next to its ROM.
struct CoreSave: Equatable {
    let data: Data
    let modifiedAt: Date
}
