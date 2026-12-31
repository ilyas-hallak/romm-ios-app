import Foundation

/// One state of a save file from another emulator app.
struct ExternalSaveCopy: Identifiable, Hashable {
    let romId: Int
    let emulator: ExternalEmulatorID
    let fileName: String
    /// When the app wrote it, which decides whether it is newer than the server's.
    let modifiedAt: Date

    /// The same for every state of the same file.
    var id: String { "\(romId)/\(emulator.rawValue)/\(fileName)" }
}
