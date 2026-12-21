//
//  FileCollectionsCacheRepository.swift
//  romm
//
//  Keeps the collections cache as small JSON files, one folder per server,
//  so signing in to another server never shows the old one's collections.
//

import Foundation

final class FileCollectionsCacheRepository: PCollectionsCacheRepository {
    private let baseURL: URL
    private let serverURL: () -> String?
    private let fileManager: FileManager
    private let logger = Logger.data

    init(
        baseURL: URL = DefaultFileSystemService.documentsDirectory().appendingPathComponent("CollectionsCache"),
        serverURL: @escaping () -> String?,
        fileManager: FileManager = .default
    ) {
        self.baseURL = baseURL
        self.serverURL = serverURL
        self.fileManager = fileManager
    }

    func snapshot() -> CollectionsSnapshot? {
        read(CollectionsSnapshot.self, from: "collections")
    }

    func saveSnapshot(_ snapshot: CollectionsSnapshot) {
        write(snapshot, to: "collections")
    }

    func roms(forCollectionKey key: String) -> [CachedCollectionRom]? {
        read([CachedCollectionRom].self, from: "roms-\(key)")
    }

    func saveRoms(_ roms: [CachedCollectionRom], forCollectionKey key: String) {
        write(roms, to: "roms-\(key)")
    }

    private func fileURL(_ name: String) -> URL? {
        guard let serverURL = serverURL(), !serverURL.isEmpty else { return nil }
        let folder = serverURL.unicodeScalars
            .map { CharacterSet.alphanumerics.contains($0) ? String($0) : "_" }
            .joined()
        return baseURL.appendingPathComponent(folder).appendingPathComponent("\(name).json")
    }

    private func read<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let url = fileURL(name), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    // A failed write only costs the offline view, so it is logged and otherwise ignored.
    private func write<T: Encodable>(_ value: T, to name: String) {
        guard let url = fileURL(name) else { return }
        do {
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(value).write(to: url, options: .atomic)
        } catch {
            logger.error("Could not cache \(name): \(error)")
        }
    }
}
