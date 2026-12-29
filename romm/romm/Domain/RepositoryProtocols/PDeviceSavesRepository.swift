import Foundation

/// Every save on this device, no matter which server or account it is from.
/// Only for logging out: everything else works with `PSaveStore`, which shows
/// the signed in account's saves.
protocol PDeviceSavesRepository {
    /// The folders saves are filed in, `nil` for saves from before they were
    /// kept apart.
    func accountIds() throws -> [String?]
    func saves(of accountId: String?) -> PSaveStore
    /// True while a save of an external emulator app waits to be uploaded.
    func hasWaitingSaves(_ key: ServerDataKey) -> Bool
    /// Saves in the emulator cores' own files, outside the save store.
    func coreSaves() throws -> [CoreSave]
    /// Keeps going past a file that cannot be removed and throws the first
    /// failure at the end.
    func deleteAll() throws
}

/// A battery save in an emulator core's own file.
struct CoreSave: Equatable {
    /// The games this file can belong to. Empty when nothing on this device
    /// tells, more than one when only the ROM is known.
    let games: [ServerDataKey]
    /// Tells games apart that are not known by id.
    let name: String
    /// `nil` when the file cannot be read or is never copied to the save store.
    let data: Data?
    let modifiedAt: Date
}
