import Foundation

@Observable
@MainActor
final class UnassignedGamesViewModel {
    struct Confirmation: Identifiable {
        let game: UnassignedGame
        let serverGameName: String
        let serverFileName: String?

        var id: Int { game.id }
    }

    private(set) var games: [UnassignedGame] = []
    /// The game whose counterpart is being looked up.
    private(set) var checkingGameId: Int?
    var confirmation: Confirmation?
    var errorMessage: String?

    private let assignUseCase: PAssignLocalGameUseCase

    init(factory: PDependencyFactory = DefaultDependencyFactory.shared) {
        self.assignUseCase = factory.makeAssignLocalGameUseCase()
        load()
    }

    func load() {
        games = assignUseCase.unassignedGames()
    }

    /// The name as text, since interpolating the Int formats it for the locale.
    func displayName(of game: UnassignedGame) -> String {
        game.name ?? String(localized: "Saves of ROM \(String(game.id))")
    }

    func prepareAssignment(of game: UnassignedGame) async {
        checkingGameId = game.id
        defer { checkingGameId = nil }
        do {
            guard let rom = try await assignUseCase.serverGame(for: game) else {
                errorMessage = String(localized: "This server has no game under the same id, so the saves cannot be assigned to it.")
                return
            }
            confirmation = Confirmation(game: game, serverGameName: rom.name, serverFileName: rom.fileName)
        } catch {
            errorMessage = String(localized: "The server could not be reached. Try again later.")
        }
    }

    func assign(_ confirmation: Confirmation) {
        if !assignUseCase.assign(confirmation.game) {
            errorMessage = String(localized: "This device already has saves for this game from this server. Nothing was changed.")
        }
        load()
    }
}
