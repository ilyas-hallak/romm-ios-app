import Foundation

protocol PGetContinuePlayingUseCase {
    /// Downloaded ROMs played on this device, most recently played first.
    func execute() throws -> [ContinuePlayingEntry]
}

final class GetContinuePlayingUseCase: PGetContinuePlayingUseCase {
    private let localROMRepository: PLocalROMRepository
    private let saveStore: PSaveStore

    init(localROMRepository: PLocalROMRepository, saveStore: PSaveStore) {
        self.localROMRepository = localROMRepository
        self.saveStore = saveStore
    }

    func execute() throws -> [ContinuePlayingEntry] {
        try localROMRepository.getAllDownloadedROMs()
            .compactMap { rom in
                rom.lastPlayedAt.map { ContinuePlayingEntry(rom: rom, lastPlayedAt: $0, resumeSlot: newestSlot(romId: rom.id)) }
            }
            .sorted { $0.lastPlayedAt > $1.lastPlayedAt }
    }

    /// Same pick as the iPhone's "Continue" card: the most recently written state.
    private func newestSlot(romId: Int) -> Int? {
        let states = (try? saveStore.listStates(romId: romId)) ?? []
        return states.max { $0.modifiedAt < $1.modifiedAt }?.slot
    }
}
