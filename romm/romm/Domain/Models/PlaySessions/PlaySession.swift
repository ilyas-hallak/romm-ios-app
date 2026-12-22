import Foundation

/// One game played from start to quit, in the shape the server wants it.
nonisolated struct PlaySession: Codable, Equatable, Identifiable {
    let id: UUID
    let romId: Int
    /// The sign-in it was played under. The user id is not always known at that
    /// moment, for example offline, so it is looked up later by this date.
    let loginDate: Date
    let startTime: Date
    let endTime: Date
    let durationMs: Int
    /// False while the game is still running.
    var isFinished: Bool
}

/// Who a play session belongs to.
nonisolated struct PlaySessionAccount: Codable, Equatable {
    let serverURL: String
    let userId: Int

    init(serverURL: String, userId: Int) {
        self.serverURL = serverURL
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            .lowercased()
        self.userId = userId
    }
}

/// The server's answer for one session of a batch.
enum PlaySessionSubmitResult: Equatable {
    /// Stored now or by an earlier attempt.
    case stored
    case rejected
}
