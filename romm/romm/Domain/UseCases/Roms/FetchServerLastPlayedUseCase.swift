import Foundation

protocol PFetchServerLastPlayedUseCase {
    /// Looks up the server's `last_played` for exactly the given ROM ids, in
    /// one request. ROMs the server has no timestamp for are left out.
    func execute(romIds: [Int]) async throws -> [Int: Date]
}

final class FetchServerLastPlayedUseCase: PFetchServerLastPlayedUseCase {
    private let romsRepository: PRomsRepository

    init(romsRepository: PRomsRepository) {
        self.romsRepository = romsRepository
    }

    func execute(romIds: [Int]) async throws -> [Int: Date] {
        // Negative ids are local games this server does not have.
        let serverIds = romIds.filter { $0 > 0 }
        guard !serverIds.isEmpty else { return [:] }

        let roms = try await romsRepository.getRoms(byIds: serverIds)

        var result: [Int: Date] = [:]
        for rom in roms {
            if let lastPlayed = rom.lastPlayed {
                result[rom.id] = lastPlayed
            }
        }
        return result
    }
}
