import Foundation

/// A game on this device whose server is not known.
struct UnassignedGame: Identifiable, Equatable {
    /// The id its data is stored under.
    let id: Int
    /// `nil` when only saves are left.
    let name: String?
}

protocol PAssignLocalGameUseCase {
    func unassignedGames() -> [UnassignedGame]
    /// The game the signed in server has under this id, `nil` for none.
    func serverGame(for game: UnassignedGame) async throws -> Rom?
    /// - Returns: false when this server already has saves for that id.
    func assign(_ game: UnassignedGame) -> Bool
}

final class AssignLocalGameUseCase: PAssignLocalGameUseCase {
    private let localROMRepository: PLocalROMRepository
    private let romsRepository: PRomsRepository
    private let serverData: PServerDataRepository

    init(
        localROMRepository: PLocalROMRepository,
        romsRepository: PRomsRepository,
        serverData: PServerDataRepository
    ) {
        self.localROMRepository = localROMRepository
        self.romsRepository = romsRepository
        self.serverData = serverData
    }

    func unassignedGames() -> [UnassignedGame] {
        let roms = ((try? localROMRepository.getAllDownloadedROMs()) ?? []).filter { $0.serverId == nil }
        return serverData.unassignedIds().map { id in
            UnassignedGame(id: id, name: roms.first { abs($0.id) == id }?.name)
        }
    }

    func serverGame(for game: UnassignedGame) async throws -> Rom? {
        try await romsRepository.getRoms(byIds: [game.id]).first { $0.id == game.id }
    }

    func assign(_ game: UnassignedGame) -> Bool {
        serverData.assign(storedId: game.id)
    }
}
