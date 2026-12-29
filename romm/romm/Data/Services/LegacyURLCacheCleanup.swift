//
//  LegacyURLCacheCleanup.swift
//  romm
//

import Foundation

/// Older versions let URLCache store signed-in requests, so the password and
/// tokens are still in its files. Deletes them once, and has to run before the
/// first request opens the cache.
struct LegacyURLCacheCleanup {
    static let doneKey = "urlCache.credentialsRemoved"

    private let directory: URL
    private let userDefaults: UserDefaults
    private let fileManager = FileManager.default

    init(directory: URL = Self.defaultDirectory, userDefaults: UserDefaults = .standard) {
        self.directory = directory
        self.userDefaults = userDefaults
    }

    func run() {
        guard !userDefaults.bool(forKey: Self.doneKey) else { return }
        do {
            for name in ["Cache.db", "Cache.db-wal", "Cache.db-shm", "fsCachedData"] {
                let file = directory.appendingPathComponent(name)
                guard fileManager.fileExists(atPath: file.path) else { continue }
                try fileManager.removeItem(at: file)
            }
            userDefaults.set(true, forKey: Self.doneKey)
        } catch {
            Logger.data.error("Failed to delete the old URL cache: \(error)")
        }
    }

    private static var defaultDirectory: URL {
        URL.cachesDirectory.appendingPathComponent(Bundle.main.bundleIdentifier ?? "", isDirectory: true)
    }
}
