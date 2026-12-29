import Foundation

/// Other emulator apps know nothing of accounts and keep one save per game, so
/// this remembers whose it is.
protocol PExternalSaveOwnerStore {
    /// False when it is someone else's, or when nobody has said whose it is.
    func isOwn(_ file: ExternalSaveFile, in emulator: ExternalEmulatorID) -> Bool
    func claim(_ file: ExternalSaveFile, in emulator: ExternalEmulatorID)
}
