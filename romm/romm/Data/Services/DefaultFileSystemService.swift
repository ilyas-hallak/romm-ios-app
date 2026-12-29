import Foundation

nonisolated final class DefaultFileSystemService: PFileSystemService {
    private let fileManager: FileManager

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    func fileExists(at url: URL) -> Bool {
        fileManager.fileExists(atPath: url.path)
    }

    func fileSize(at url: URL) -> Int? {
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path) else { return nil }
        return attributes[.size] as? Int
    }

    func firstBytes(of url: URL, count: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        return try? handle.read(upToCount: count)
    }

    func documentsDirectory() -> URL {
        Self.documentsDirectory(fileManager: fileManager)
    }

    /// The one place that decides where the app keeps its files (ROMs, saves,
    /// BIOS, skins). Code without an injected service reads it from here too.
    ///
    /// tvOS only lets an app write to its caches, which the system may purge.
    nonisolated static func documentsDirectory(fileManager: FileManager = .default) -> URL {
        #if os(tvOS)
        fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        #else
        fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        #endif
    }

    func cachesDirectory() -> URL {
        fileManager.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    }

    func createDirectory(at url: URL, withIntermediateDirectories: Bool) throws {
        try fileManager.createDirectory(at: url, withIntermediateDirectories: withIntermediateDirectories)
    }

    func contentsOfDirectory(at url: URL, skipHidden: Bool) throws -> [URL] {
        try fileManager.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: skipHidden ? [.skipsHiddenFiles] : []
        )
    }

    func removeItem(at url: URL) throws {
        try fileManager.removeItem(at: url)
    }

    func moveItem(at source: URL, to destination: URL) throws {
        try fileManager.moveItem(at: source, to: destination)
    }

    func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
    }
}
