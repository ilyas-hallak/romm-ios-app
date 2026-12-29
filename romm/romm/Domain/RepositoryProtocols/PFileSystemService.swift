import Foundation

nonisolated protocol PFileSystemService {
    func fileExists(at url: URL) -> Bool
    func fileSize(at url: URL) -> Int?
    /// The first `count` bytes, or fewer when the file is shorter.
    func firstBytes(of url: URL, count: Int) -> Data?
    func documentsDirectory() -> URL
    func cachesDirectory() -> URL
    func createDirectory(at url: URL, withIntermediateDirectories: Bool) throws
    func contentsOfDirectory(at url: URL, skipHidden: Bool) throws -> [URL]
    func removeItem(at url: URL) throws
    func moveItem(at source: URL, to destination: URL) throws
    func write(_ data: Data, to url: URL) throws
}
