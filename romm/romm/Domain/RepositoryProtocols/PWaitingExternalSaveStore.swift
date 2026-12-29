import Foundation

/// Copies of external saves that could not be sent yet, kept per account.
protocol PWaitingExternalSaveStore {
    func all() -> [ExternalSaveCopy]
    func data(of save: ExternalSaveCopy) throws -> Data
    /// Replaces an older copy of the same file.
    func add(_ save: ExternalSaveCopy, data: Data) throws
    func remove(_ save: ExternalSaveCopy) throws
}
