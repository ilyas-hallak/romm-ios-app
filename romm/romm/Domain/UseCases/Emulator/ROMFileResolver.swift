import Foundation
import ZIPFoundation
import SWCompression

enum DeltaGameType: String, CaseIterable {
    case gba
    case snes
    case genesis
    case nes
    case gbc
    case n64
    case ds
}

enum ROMFileResolverError: Error, LocalizedError {
    case noMatchingFile(gameType: DeltaGameType, found: [String])
    case noMatchingExtension(found: [String])
    case damagedFile(fileName: String)
    case directoryNotFound(path: String)
    case directoryEmpty(path: String, contents: String)
    case unsupportedArchive(fileName: String)
    case fileTooLarge(gameType: DeltaGameType, maxBytes: Int)

    var errorDescription: String? {
        switch self {
        case .noMatchingFile(let gameType, let found):
            return Self.noGameMessage(kind: "\(gameType.rawValue.uppercased()) game", found: found)
        case .noMatchingExtension(let found):
            return Self.noGameMessage(kind: "playable game", found: found)
        case .damagedFile(let fileName):
            return "\"\(fileName)\" is damaged or was not downloaded completely.\n\(Self.downloadAgainHint)"
        case .directoryNotFound(let path):
            return "ROM directory not found:\n\(URL(fileURLWithPath: path).lastPathComponent)"
        case .directoryEmpty(let path, let contents):
            return "No ROM file in directory:\n\(URL(fileURLWithPath: path).lastPathComponent)\nFound: \(contents.isEmpty ? "(empty)" : contents)"
        case .unsupportedArchive(let fileName):
            return "Archive format not supported: \(fileName)\nPlease use .gbc / .gb / .zip format on the server."
        case .fileTooLarge(let gameType, let maxBytes):
            let name = gameType.rawValue.uppercased()
            let maxMB = maxBytes / (1024 * 1024)
            return "This \(name) file is larger than \(maxMB) MB, so it can't be a valid \(name) game. Check the file on your RomM server."
        }
    }

    private static let downloadAgainHint = "Delete the download and download the game again."

    private static func noGameMessage(kind: String, found: [String]) -> String {
        let contents = found.isEmpty ? "It is empty." : "It only has: \(found.prefix(5).joined(separator: ", "))"
        return "This download contains no \(kind).\n\(contents)\n"
            + "Check the files on your RomM server. If they are fine there: \(downloadAgainHint)"
    }
}

nonisolated protocol PROMFileResolver {
    func resolve(rom: DownloadedROM, baseURL: URL, gameType: DeltaGameType) throws -> URL
    func resolve(rom: DownloadedROM, baseURL: URL, allowedExtensions: Set<String>) throws -> URL
}

/// Runs off the main actor: unpacking and hashing a ROM is slow enough to be
/// felt on the Play tap (see `ResolveExternalGameIdentifierUseCase`).
nonisolated final class ROMFileResolver: PROMFileResolver {
    private let fileSystem: PFileSystemService

    private let extensions: [DeltaGameType: Set<String>] = [
        .gba: ["gba"],
        .snes: ["smc", "sfc", "fig", "swc", "snes", "mgd"],
        .genesis: ["md", "gen", "smd", "bin", "sg", "sms"],
        .nes: ["nes", "fds", "unf", "unif"],
        .gbc: ["gbc", "gb", "cgb", "sgb"],
        .n64: ["n64", "z64", "v64", "rom"],
        .ds: ["nds", "dsi", "ids", "srl"]
    ]

    private func log(_ message: String) {
        Task { @MainActor in Logger.emulator.debug(message) }
    }

    // A real GBA ROM is never larger than this; the vendored core memcpy's
    // straight into a fixed 32 MiB buffer and overflows on anything bigger.
    private let maxFileSizeBytes: [DeltaGameType: Int] = [
        .gba: 33_554_432
    ]

    init(fileSystem: PFileSystemService) {
        self.fileSystem = fileSystem
    }

    func resolve(rom: DownloadedROM, baseURL: URL, gameType: DeltaGameType) throws -> URL {
        let allowed = extensions[gameType] ?? []
        let url: URL
        do {
            url = try resolveVerified(rom: rom, baseURL: baseURL, allowed: allowed)
        } catch ROMFileResolverError.noMatchingExtension(let found) {
            throw ROMFileResolverError.noMatchingFile(gameType: gameType, found: found)
        }
        if let maxBytes = maxFileSizeBytes[gameType],
           let size = fileSystem.fileSize(at: url),
           size > maxBytes {
            throw ROMFileResolverError.fileTooLarge(gameType: gameType, maxBytes: maxBytes)
        }
        return url
    }

    func resolve(rom: DownloadedROM, baseURL: URL, allowedExtensions: Set<String>) throws -> URL {
        try resolveVerified(rom: rom, baseURL: baseURL, allowed: allowedExtensions)
    }

    private func resolveVerified(rom: DownloadedROM, baseURL: URL, allowed: Set<String>) throws -> URL {
        let url = try resolveInternal(rom: rom, baseURL: baseURL, allowed: allowed)
        guard !isDamaged(url) else {
            throw ROMFileResolverError.damagedFile(fileName: url.lastPathComponent)
        }
        return url
    }

    /// The cores do not check what they load, they crash on a file without a
    /// game in it. Older app versions stored a ZIP of the whole folder under the
    /// name of every file in it.
    private func isDamaged(_ url: URL) -> Bool {
        if fileSystem.fileSize(at: url) == 0 { return true }
        return fileSystem.firstBytes(of: url, count: Self.zipSignature.count) == Self.zipSignature
    }

    private static let zipSignature = Data([0x50, 0x4B, 0x03, 0x04])

    private func resolveInternal(rom: DownloadedROM, baseURL: URL, allowed: Set<String>) throws -> URL {
        let available = rom.files.map { $0.fileName }
        log("[ROMFileResolver] allowed=\(allowed) files=\(available)")

        if let direct = Self.gameFile(in: available, allowed: allowed) {
            return try locate(file: direct, rom: rom, baseURL: baseURL)
        }

        if let zipFile = rom.files.first(where: { ($0.fileName as NSString).pathExtension.lowercased() == "zip" }) {
            let zipURL = try locate(file: zipFile.fileName, rom: rom, baseURL: baseURL)
            return try extractROM(from: zipURL, allowed: allowed)
        }

        if let sevenZipFile = rom.files.first(where: { ($0.fileName as NSString).pathExtension.lowercased() == "7z" }) {
            let sevenZipURL = try locate(file: sevenZipFile.fileName, rom: rom, baseURL: baseURL)
            return try extractSevenZipROM(from: sevenZipURL, allowed: allowed)
        }

        // Fallback: scan the ROM directory directly (handles old downloads with empty files metadata)
        let romDir = baseURL.appendingPathComponent(rom.localDirectory, isDirectory: true)
        let dirExists = fileSystem.fileExists(at: romDir)
        log("[ROMFileResolver] fallback scan dir=\(romDir.path) exists=\(dirExists)")
        if let contents = try? fileSystem.contentsOfDirectory(at: romDir, skipHidden: false) {
            let names = contents.map { $0.lastPathComponent }
            log("[ROMFileResolver] dir contents: \(names)")
            if let match = contents.first(where: { allowed.contains($0.pathExtension.lowercased()) }) {
                log("[ROMFileResolver] fallback dir scan found: \(match.path)")
                return match
            }
            if let zipFile = contents.first(where: { $0.pathExtension.lowercased() == "zip" }) {
                return try extractROM(from: zipFile, allowed: allowed)
            }
            if let sevenZipFile = contents.first(where: { $0.pathExtension.lowercased() == "7z" }) {
                return try extractSevenZipROM(from: sevenZipFile, allowed: allowed)
            }
            throw ROMFileResolverError.directoryEmpty(
                path: romDir.path,
                contents: names.prefix(5).joined(separator: ", ")
            )
        }

        throw ROMFileResolverError.directoryNotFound(path: romDir.path)
    }

    /// A disc comes as one file per track plus a sheet that lists them. Only the
    /// sheet loads the whole disc, and a playlist all discs of a game.
    private static let discSheetExtensions = ["m3u", "cue", "gdi", "ccd", "toc"]

    private static func gameFile(in fileNames: [String], allowed: Set<String>) -> String? {
        let candidates = fileNames.filter { allowed.contains(fileExtension(of: $0)) }
        let sheets = discSheetExtensions.lazy.compactMap { sheet in
            candidates.first { fileExtension(of: $0) == sheet }
        }
        return sheets.first ?? candidates.first
    }

    private static func fileExtension(of fileName: String) -> String {
        (fileName as NSString).pathExtension.lowercased()
    }

    private func locate(file fileName: String, rom: DownloadedROM, baseURL: URL) throws -> URL {
        let primary = baseURL
            .appendingPathComponent(rom.localDirectory, isDirectory: true)
            .appendingPathComponent(fileName)
        if fileSystem.fileExists(at: primary) {
            return primary
        }
        if let platformDirs = try? fileSystem.contentsOfDirectory(at: baseURL, skipHidden: true) {
            for platformDir in platformDirs {
                let candidate = platformDir
                    .appendingPathComponent(rom.name, isDirectory: true)
                    .appendingPathComponent(fileName)
                if fileSystem.fileExists(at: candidate) {
                    return candidate
                }
            }
        }
        return primary
    }

    /// Unpacked under this name first, so an unpack that was cut off is not
    /// taken for the finished game next time.
    private static let partialExtension = "partial"

    private func extractROM(from zipURL: URL, allowed: Set<String>) throws -> URL {
        let cacheDir = fileSystem.cachesDirectory()
            .appendingPathComponent("UnzippedROMs", isDirectory: true)
            .appendingPathComponent(zipURL.deletingPathExtension().lastPathComponent, isDirectory: true)

        if let existing = reusableGame(in: cacheDir, allowed: allowed) {
            log("[ROMFileResolver] cached unzip hit: \(existing.path)")
            return existing
        }

        try fileSystem.createDirectory(at: cacheDir, withIntermediateDirectories: true)

        let archive = try Archive(url: zipURL, accessMode: .read)
        for entry in archive where allowed.contains((entry.path as NSString).pathExtension.lowercased()) {
            let dest = cacheDir.appendingPathComponent((entry.path as NSString).lastPathComponent)
            let partial = dest.appendingPathExtension(Self.partialExtension)
            try? fileSystem.removeItem(at: partial)
            _ = try archive.extract(entry, to: partial)
            try fileSystem.moveItem(at: partial, to: dest)
            log("[ROMFileResolver] extracted \(entry.path) -> \(dest.path)")
            return dest
        }

        throw ROMFileResolverError.noMatchingExtension(found: archive.map(\.path))
    }

    private func extractSevenZipROM(from sevenZipURL: URL, allowed: Set<String>) throws -> URL {
        let cacheDir = fileSystem.cachesDirectory()
            .appendingPathComponent("UnzippedROMs", isDirectory: true)
            .appendingPathComponent(sevenZipURL.deletingPathExtension().lastPathComponent, isDirectory: true)

        if let existing = reusableGame(in: cacheDir, allowed: allowed) {
            log("[ROMFileResolver] cached 7z hit: \(existing.path)")
            return existing
        }

        try fileSystem.createDirectory(at: cacheDir, withIntermediateDirectories: true)

        let data = try Data(contentsOf: sevenZipURL)
        let entries = try SevenZipContainer.open(container: data)
        for entry in entries {
            let entryName = entry.info.name ?? ""
            let ext = (entryName as NSString).pathExtension.lowercased()
            guard allowed.contains(ext), let entryData = entry.data else { continue }
            let dest = cacheDir.appendingPathComponent((entryName as NSString).lastPathComponent)
            try fileSystem.write(entryData, to: dest)
            log("[ROMFileResolver] extracted 7z \(entryName) -> \(dest.path)")
            return dest
        }

        throw ROMFileResolverError.noMatchingExtension(found: entries.compactMap(\.info.name))
    }

    /// The game unpacked by an earlier start. Otherwise makes room for unpacking:
    /// a damaged game goes on its own, since its battery save sits next to it.
    /// Without any game the folder belongs to another ROM with the same file name.
    private func reusableGame(in cacheDir: URL, allowed: Set<String>) -> URL? {
        guard let game = firstROM(in: cacheDir, allowed: allowed) else {
            try? fileSystem.removeItem(at: cacheDir)
            return nil
        }
        guard isDamaged(game) else { return game }
        try? fileSystem.removeItem(at: game)
        return nil
    }

    private func firstROM(in dir: URL, allowed: Set<String>) -> URL? {
        guard let contents = try? fileSystem.contentsOfDirectory(at: dir, skipHidden: true) else { return nil }
        return contents.first { allowed.contains($0.pathExtension.lowercased()) }
    }

}
