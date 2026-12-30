import Foundation

/// Looks up what is on disk, so the index can tell legacy data from new data.
nonisolated protocol PServerDataFiles: Sendable {
    /// Every ROM id with data that carries no server.
    func legacyRomIds() throws -> Set<Int>
    func hasData(serverId: String, romId: Int) -> Bool
    func hasSaves(serverId: String, romId: Int) -> Bool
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
        let saves = try contents(of: "Saves").compactMap { Int($0.lastPathComponent) }
        let coreSaves = try contents(of: "LibretroSaves").compactMap { file in
            file.lastPathComponent.split(separator: "-").first.flatMap { Int($0) }
        }
        let roms = try romTags().filter { $0.serverId == nil }.map(\.romId)
        return Set(saves + coreSaves + roms)
    }

    func hasData(serverId: String, romId: Int) -> Bool {
        hasSaves(serverId: serverId, romId: romId)
            || ((try? romTags()) ?? []).contains { $0.serverId == serverId && $0.romId == romId }
    }

    func hasSaves(serverId: String, romId: Int) -> Bool {
        let key = ServerDataKey(serverId: serverId, romId: romId)
        let saves = documents.appendingPathComponent("Saves").appendingPathComponent(key.path)
        if FileManager.default.fileExists(atPath: saves.path) { return true }
        return ((try? contents(of: "LibretroSaves")) ?? [])
            .contains { $0.lastPathComponent.hasPrefix(key.fileNamePrefix + "-") }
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
