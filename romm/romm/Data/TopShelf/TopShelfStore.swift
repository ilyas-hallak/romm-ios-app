//
//  TopShelfStore.swift
//  romm
//
//  The Continue Playing row as the Apple TV app hands it to its Top Shelf
//  extension. Compiled into both, so they always agree on the format.
//

import Foundation

nonisolated struct TopShelfItem: Codable, Equatable {
    let romId: Int
    let title: String
}

nonisolated struct TopShelfStore {
    private static let snapshotKey = "topShelfItems"
    private static let appGroupInfoKey = "RommAppGroup"

    private let defaults: UserDefaults
    private let coversDirectory: URL
    private let fileManager = FileManager.default

    init(defaults: UserDefaults, coversDirectory: URL) {
        self.defaults = defaults
        self.coversDirectory = coversDirectory
    }

    /// The store in the App Group named in the bundle's Info.plist, `nil`
    /// when the build isn't entitled to it. Covers go to Caches, the only
    /// place tvOS lets an app write to, in the shared container as well.
    init?(bundle: Bundle = .main) {
        guard let group = bundle.object(forInfoDictionaryKey: Self.appGroupInfoKey) as? String,
              let defaults = UserDefaults(suiteName: group),
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { return nil }
        let covers = container
            .appendingPathComponent("Library/Caches/TopShelf", isDirectory: true)
        self.init(defaults: defaults, coversDirectory: covers)
    }

    func items() -> [TopShelfItem] {
        guard let data = defaults.data(forKey: Self.snapshotKey) else { return [] }
        return (try? JSONDecoder().decode([TopShelfItem].self, from: data)) ?? []
    }

    /// Replaces the items and drops the covers of games no longer in them.
    func write(_ items: [TopShelfItem]) {
        defaults.set(try? JSONEncoder().encode(items), forKey: Self.snapshotKey)
        let kept = Set(items.map { coverURL(romId: $0.romId).lastPathComponent })
        let files = (try? fileManager.contentsOfDirectory(atPath: coversDirectory.path)) ?? []
        for file in files where !kept.contains(file) {
            try? fileManager.removeItem(at: coversDirectory.appendingPathComponent(file))
        }
    }

    /// The cover's file, `nil` while there is none. tvOS may purge Caches at
    /// any time, so this is checked on every read.
    func cover(romId: Int) -> URL? {
        let url = coverURL(romId: romId)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    func writeCover(_ data: Data, romId: Int) throws {
        try fileManager.createDirectory(at: coversDirectory, withIntermediateDirectories: true)
        try data.write(to: coverURL(romId: romId), options: .atomic)
    }

    private func coverURL(romId: Int) -> URL {
        coversDirectory.appendingPathComponent("\(romId).jpg")
    }
}
