import Foundation

/// Looks up what is on disk, so the index can tell legacy data from new data.
nonisolated protocol PServerDataFiles: Sendable {
    /// Every ROM id with data that carries no server.
    func legacyRomIds() throws -> Set<Int>
    /// Those of them that have saves.
    func legacySaveIds() throws -> Set<Int>
    func hasROM(serverId: String, romId: Int) -> Bool
    func hasSaves(accountId: String, romId: Int) -> Bool
    /// Whether there is a save of any game.
    func hasSaves(accountId: String) -> Bool
}

nonisolated struct ServerDataFiles: PServerDataFiles {
    private struct Tag: Decodable {
        let romId: Int
        let serverId: String?
    }

    private let documents: URL

    init(documents: URL = URL.documentsDirectory) {
        self.documents = documents
    }

    func legacyRomIds() throws -> Set<Int> {
        try legacySaveIds().union(romTags().filter { $0.serverId == nil }.map(\.romId))
    }

    func legacySaveIds() throws -> Set<Int> {
        let saves = try contents(of: "Saves").compactMap { Int($0.lastPathComponent) }
        let coreSaves = try contents(of: "LibretroSaves").compactMap { file in
            file.lastPathComponent.split(separator: "-").first.flatMap { Int($0) }
        }
        return Set(saves + coreSaves)
    }

    func hasROM(serverId: String, romId: Int) -> Bool {
        ((try? romTags()) ?? []).contains { $0.serverId == serverId && $0.romId == romId }
    }

    func hasSaves(accountId: String, romId: Int) -> Bool {
        let key = ServerDataKey(accountId: accountId, romId: romId)
        let saves = documents.appendingPathComponent("Saves").appendingPathComponent(key.path)
        return FileManager.default.fileExists(atPath: saves.path) || hasCoreSave(prefix: key.fileNamePrefix)
    }

    func hasSaves(accountId: String) -> Bool {
        let folder = documents.appendingPathComponent("Saves").appendingPathComponent(accountId)
        return FileManager.default.fileExists(atPath: folder.path) || hasCoreSave(prefix: accountId)
    }

    private func hasCoreSave(prefix: String) -> Bool {
        ((try? contents(of: "LibretroSaves")) ?? []).contains { $0.lastPathComponent.hasPrefix(prefix + "-") }
    }

    private func romTags() throws -> [Tag] {
        try contents(of: "ROMs").flatMap { platform in
            guard platform.hasDirectoryPath else { return [Tag]() }
            return try FileManager.default
                .contentsOfDirectory(at: platform, includingPropertiesForKeys: nil)
                .compactMap { rom in
                    let file = rom.appendingPathComponent(".metadata.json")
                    return (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Tag.self, from: $0) }
                }
        }
    }

    private func contents(of folder: String) throws -> [URL] {
        let url = documents.appendingPathComponent(folder)
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey])
    }
}
