import Foundation

/// The Delta cores keep a game's battery save next to its ROM file, or next to
/// the unpacked copy of it. All accounts of a server share the download, and
/// archives with the same name share the unpacked copy, so the file there may
/// be someone else's.
///
/// Before a game starts this puts a foreign file aside under its owner's name
/// and brings back the player's own.
struct CoreSaveOwnership {
    let saveURL: URL
    let key: ServerDataKey
    /// Gambatte works on a copy in here and reads it again on the next start.
    let workDirectory: URL

    private let fileManager = FileManager.default

    init(saveURL: URL, key: ServerDataKey, workDirectory: URL = FileManager.default.temporaryDirectory) {
        self.saveURL = saveURL
        self.key = key
        self.workDirectory = workDirectory
    }

    /// Throws when a foreign file is still in place, the game must not start then.
    func takeOver() throws {
        let owner = try? String(contentsOf: markerURL, encoding: .utf8)
        if owner != key.fileNamePrefix {
            // Only saves from before accounts were kept apart carry no mark.
            let isOwn = owner == nil && key.accountId == nil
            let parked = isOwn ? [] : try park(for: owner ?? "unclaimed")
            do {
                try fileManager.createDirectory(at: saveURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try Data(key.fileNamePrefix.utf8).write(to: markerURL, options: .atomic)
            } catch {
                for file in parked { try? fileManager.moveItem(at: file.aside, to: file.url) }
                throw error
            }
            try removeWorkingCopies()
        }
        try restoreOwn()
    }

    private var markerURL: URL { saveURL.appendingPathExtension("owner") }
    /// The Game Boy clock is a file of its own.
    private var fileURLs: [URL] { [saveURL, saveURL.deletingPathExtension().appendingPathExtension("rtc")] }

    private func park(for owner: String) throws -> [(url: URL, aside: URL)] {
        var parked: [(url: URL, aside: URL)] = []
        for url in fileURLs where fileManager.fileExists(atPath: url.path) {
            var aside = url.appendingPathExtension(owner)
            if fileManager.fileExists(atPath: aside.path) {
                aside = url.appendingPathExtension("\(UUID().uuidString)-\(owner)")
            }
            do {
                try fileManager.moveItem(at: url, to: aside)
            } catch {
                for file in parked { try? fileManager.moveItem(at: file.aside, to: file.url) }
                throw error
            }
            parked.append((url, aside))
        }
        return parked
    }

    private func restoreOwn() throws {
        for url in fileURLs {
            let own = url.appendingPathExtension(key.fileNamePrefix)
            guard fileManager.fileExists(atPath: own.path), !fileManager.fileExists(atPath: url.path) else { continue }
            try fileManager.moveItem(at: own, to: url)
        }
    }

    private func removeWorkingCopies() throws {
        for url in fileURLs {
            let copy = workDirectory.appendingPathComponent(url.lastPathComponent)
            guard fileManager.fileExists(atPath: copy.path) else { continue }
            try fileManager.removeItem(at: copy)
        }
    }
}
