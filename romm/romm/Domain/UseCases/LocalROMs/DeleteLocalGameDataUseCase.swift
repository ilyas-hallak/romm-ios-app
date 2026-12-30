import Foundation

protocol PDeleteLocalGameDataUseCase {
    func execute() throws
}

/// Removes every downloaded ROM with its files, and every save and save state
/// on this device: synced or not, and those of other servers and accounts too.
/// The caller has to warn first.
final class DeleteLocalGameDataUseCase: PDeleteLocalGameDataUseCase {
    private let localROMRepository: PLocalROMRepository
    private let deviceSaves: PDeviceSavesRepository

    init(localROMRepository: PLocalROMRepository, deviceSaves: PDeviceSavesRepository) {
        self.localROMRepository = localROMRepository
        self.deviceSaves = deviceSaves
    }

    /// Keeps going past an item that cannot be removed and throws the first
    /// failure at the end, so one stuck folder does not keep the rest.
    func execute() throws {
        var firstError: Error?
        func attempt(_ delete: () throws -> Void) {
            do { try delete() } catch { firstError = firstError ?? error }
        }
        attempt {
            for rom in try localROMRepository.getAllDownloadedROMs() {
                attempt { try localROMRepository.deleteDownloadedROM(rom) }
            }
        }
        attempt { try deviceSaves.deleteAll() }
        if let firstError { throw firstError }
    }
}
