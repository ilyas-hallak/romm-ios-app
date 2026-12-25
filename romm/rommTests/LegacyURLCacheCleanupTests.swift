import Testing
import Foundation
@testable import romm

@MainActor
struct LegacyURLCacheCleanupTests {
    @Test func removesTheOldCacheOnceAndNothingElse() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let defaults = try #require(UserDefaults(suiteName: "test.\(UUID().uuidString)"))
        let cleanup = LegacyURLCacheCleanup(directory: directory, userDefaults: defaults)
        func write(_ name: String) throws { try Data("x".utf8).write(to: directory.appendingPathComponent(name)) }
        func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() }

        try write("Cache.db")
        try write("Cache.db-wal")
        try write("covers")
        cleanup.run()
        #expect(try files() == ["covers"])

        try write("Cache.db")
        cleanup.run()
        #expect(try files() == ["Cache.db", "covers"])
    }
}
