//
//  DiscPlaylistWriter.swift
//  romm
//
//  A game stored as one folder can hold several discs. The core only learns
//  about all of them from an m3u playlist, which most such folders don't have.
//

import Foundation

protocol PDiscPlaylistWriter {
    /// A playlist of all discs in the download. `nil` when the download brings
    /// its own, or is not several discs of one game.
    func playlist(for rom: DownloadedROM, baseURL: URL, allowedExtensions: Set<String>) throws -> URL?
}

final class DiscPlaylistWriter: PDiscPlaylistWriter {
    private let fileSystem: PFileSystemService

    init(fileSystem: PFileSystemService) {
        self.fileSystem = fileSystem
    }

    func playlist(for rom: DownloadedROM, baseURL: URL, allowedExtensions: Set<String>) throws -> URL? {
        let discs = Self.discs(among: rom.files.map(\.fileName), allowedExtensions: allowedExtensions)
        guard discs.count > 1 else { return nil }

        let romDirectory = rom.fullPath(romsBaseURL: baseURL)
        let lines = discs.map { romDirectory.appendingPathComponent($0).path }
        // Named after the first disc, so the in-game save keeps the file name
        // it has where the first disc is started on its own.
        let name = (discs[0] as NSString).deletingPathExtension + ".m3u"
        // Its own folder, because the game folder only holds what was downloaded.
        let directory = fileSystem.cachesDirectory()
            .appendingPathComponent("DiscPlaylists", isDirectory: true)
            .appendingPathComponent(String(rom.id), isDirectory: true)
        try fileSystem.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try fileSystem.write(Data(lines.joined(separator: "\n").utf8), to: url)
        return url
    }

    /// The file to load for every disc, in disc order.
    static func discs(among fileNames: [String], allowedExtensions: Set<String>) -> [String] {
        let byExtension = Dictionary(grouping: fileNames) { ($0 as NSString).pathExtension.lowercased() }
        guard byExtension["m3u"] == nil else { return [] }
        // A sheet stands for its tracks, so with sheets only those count.
        let sheets = ["cue", "toc"].first { byExtension[$0] != nil && allowedExtensions.contains($0) }
        let candidates = sheets.flatMap { byExtension[$0] }
            ?? fileNames.filter { allowedExtensions.contains(($0 as NSString).pathExtension.lowercased()) }

        let discs = candidates.compactMap { name in GameDisc(fileName: name).map { (name: name, disc: $0) } }
        let isOneGame = Set(discs.map(\.disc.game)).count == 1
        let isOneFilePerDisc = Set(discs.map(\.disc.number)).count == discs.count
        guard isOneGame, isOneFilePerDisc else { return [] }
        return discs.sorted { $0.disc.number < $1.disc.number }.map(\.name)
    }
}
