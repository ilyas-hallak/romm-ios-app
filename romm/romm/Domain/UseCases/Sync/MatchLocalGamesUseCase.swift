import Foundation

protocol PMatchLocalGamesUseCase {
    /// Checks games without a server against the signed in one.
    /// `includingDetached` may give a listed game a different id, so it is
    /// only for the moment before anything is on screen.
    func execute(includingDetached: Bool) async
}

extension PMatchLocalGamesUseCase {
    func execute() async { await execute(includingDetached: false) }
}

/// Assigns a game when the server has the same file under the same id, and
/// marks it as another server's when it clearly has a different one. Anything
/// in between is left for the user to decide.
final class MatchLocalGamesUseCase: PMatchLocalGamesUseCase {
    private let localROMRepository: PLocalROMRepository
    private let romsRepository: PRomsRepository
    private let serverData: PServerDataRepository
    private let logger = Logger.sync

    init(
        localROMRepository: PLocalROMRepository,
        romsRepository: PRomsRepository,
        serverData: PServerDataRepository
    ) {
        self.localROMRepository = localROMRepository
        self.romsRepository = romsRepository
        self.serverData = serverData
    }

    func execute(includingDetached: Bool) async {
        let games = unassignedGames(includingDetached: includingDetached)
        guard !games.isEmpty else { return }
        let serverId = serverData.currentServerId
        let serverRoms: [Rom]
        do {
            serverRoms = try await romsRepository.getRoms(byIds: games.keys.sorted())
        } catch {
            logger.warning("Could not check local games against the server: \(error.localizedDescription)")
            return
        }
        // The user may have signed in elsewhere while the request was running.
        guard serverData.currentServerId == serverId else { return }

        // Servers that ignore the id filter answer with other games as well.
        for rom in serverRoms {
            guard let game = games[rom.id] else { continue }
            if game.isSameFile(as: rom) {
                serverData.assign(storedId: rom.id)
            } else if game.isDifferentGame(from: rom) {
                serverData.reject(storedId: rom.id)
            }
        }
    }

    /// By stored id. Without a downloaded file there is nothing to compare.
    private func unassignedGames(includingDetached: Bool) -> [Int: DownloadedROM] {
        let unassigned = Set(serverData.unassignedIds())
        guard !unassigned.isEmpty else { return [:] }
        let games = ((try? localROMRepository.getAllDownloadedROMs()) ?? []).filter { rom in
            rom.serverId == nil
                && unassigned.contains(abs(rom.id))
                && (includingDetached || !rom.isDetachedFromServer)
        }
        return Dictionary(games.map { (abs($0.id), $0) }, uniquingKeysWith: { first, _ in first })
    }
}

private extension DownloadedROM {
    func isSameFile(as rom: Rom) -> Bool {
        isSamePlatform(as: rom) && files.contains { $0.fileName == rom.fileName }
    }

    /// The same file name rules it out even when the platform differs, since
    /// RomM has renamed platform slugs before.
    func isDifferentGame(from rom: Rom) -> Bool {
        guard let fileName = rom.fileName, !files.contains(where: { $0.fileName == fileName }) else { return false }
        return !isSamePlatform(as: rom) || name.caseInsensitiveCompare(rom.name) != .orderedSame
    }

    private func isSamePlatform(as rom: Rom) -> Bool {
        guard let slug = rom.platformSlug else { return false }
        return platformSlug.caseInsensitiveCompare(slug) == .orderedSame
    }
}
