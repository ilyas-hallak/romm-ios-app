import Foundation

/// File backed queue, one JSON document under Application Support. Never
/// throws: losing a play time must not get in the way of a game.
nonisolated final class PlaySessionStore: PPlaySessionStore {
    static let fileName = "play-sessions.json"
    /// Keeps the file small when a server never takes them, an old one for example.
    static let maxSessions = 1000

    private struct Login: Codable {
        let date: Date
        let account: PlaySessionAccount
    }

    private struct Content: Codable {
        var sessions: [PlaySession] = []
        var logins: [Login] = []
    }

    private let fileURL: URL
    private let lock = NSLock()

    /// Create this once per launch: a session still marked as running can then
    /// only be from an app that was killed, so it is closed here.
    init(rootDirectory: URL = PlaySessionStore.defaultRootDirectory()) {
        fileURL = rootDirectory.appendingPathComponent(Self.fileName)
        try? FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        guard read().sessions.contains(where: { !$0.isFinished }) else { return }
        update { content in
            for index in content.sessions.indices { content.sessions[index].isFinished = true }
        }
    }

    static func defaultRootDirectory() -> URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    func save(_ session: PlaySession) {
        update { content in
            content.sessions.removeAll { $0.id == session.id }
            content.sessions.append(session)
            content.sessions = content.sessions.suffix(Self.maxSessions)
        }
    }

    func finishedSessions(of account: PlaySessionAccount) -> [PlaySession] {
        let content = read()
        let logins = Set(content.logins.filter { $0.account == account }.map(\.date))
        return content.sessions
            .filter { $0.isFinished && logins.contains($0.loginDate) }
            .sorted { $0.startTime < $1.startTime }
    }

    /// Of every account, also the ones the server has not named yet.
    func finishedSessions() -> [PlaySession] {
        read().sessions.filter(\.isFinished).sorted { $0.startTime < $1.startTime }
    }

    func remove(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        update { $0.sessions.removeAll { ids.contains($0.id) } }
    }

    func account(forLogin loginDate: Date) -> PlaySessionAccount? {
        read().logins.first { $0.date == loginDate }?.account
    }

    func setAccount(_ account: PlaySessionAccount, forLogin loginDate: Date) {
        update { content in
            content.logins.removeAll { $0.date == loginDate }
            content.logins.append(Login(date: loginDate, account: account))
        }
    }

    // MARK: - File

    private func read() -> Content {
        lock.lock()
        defer { lock.unlock() }
        return load()
    }

    private func update(_ change: (inout Content) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        var content = load()
        change(&content)
        do {
            try JSONEncoder().encode(content).write(to: fileURL, options: .atomic)
        } catch {
            log("Play sessions could not be written: \(error.localizedDescription)")
        }
    }

    private func load() -> Content {
        guard let data = try? Data(contentsOf: fileURL) else { return Content() }
        do {
            return try JSONDecoder().decode(Content.self, from: data)
        } catch {
            log("Play sessions could not be read, starting over: \(error.localizedDescription)")
            return Content()
        }
    }

    private func log(_ message: String) {
        Task { @MainActor in Logger.data.warning(message) }
    }
}
