//
//  DownloadedGameDiscs.swift
//  romm
//
//  Finds the discs of a game among the downloads. Asks again every time, so a
//  disc that finishes downloading during the game shows up too.
//

import Foundation

@MainActor
final class DownloadedGameDiscs: PGameDiscSource {
    let startedNumber: Int
    private let game: String
    private let platformSlug: String
    private let localROMRepository: PLocalROMRepository
    private let resolveROMFile: PResolveROMFileUseCase
    private let allowedExtensions: Set<String>

    /// `nil` for a game on a single disc.
    init?(
        started: DownloadedROM,
        localROMRepository: PLocalROMRepository,
        resolveROMFile: PResolveROMFileUseCase,
        allowedExtensions: Set<String>
    ) {
        guard let disc = started.disc else { return nil }
        self.startedNumber = disc.number
        self.game = disc.game
        self.platformSlug = started.platformSlug
        self.localROMRepository = localROMRepository
        self.resolveROMFile = resolveROMFile
        self.allowedExtensions = allowedExtensions
    }

    func availableNumbers() -> [Int] {
        Set(downloads().keys).union([startedNumber]).sorted()
    }

    func fileURL(forDisc number: Int) throws -> URL {
        guard let rom = downloads()[number] else { throw GetDownloadedROMError.notDownloaded }
        return try resolveROMFile.execute(
            rom: rom,
            baseURL: localROMRepository.romsBaseURL,
            allowedExtensions: allowedExtensions
        )
    }

    private func downloads() -> [Int: DownloadedROM] {
        let roms = (try? localROMRepository.getAllDownloadedROMs()) ?? []
        let discs = roms.compactMap { rom -> (Int, DownloadedROM)? in
            guard rom.platformSlug == platformSlug, let disc = rom.disc, disc.game == game,
                  rom.hasFiles(in: localROMRepository.romsBaseURL) else { return nil }
            return (disc.number, rom)
        }
        return Dictionary(discs, uniquingKeysWith: { first, _ in first })
    }
}

extension DownloadedROM {
    /// tvOS can delete the game from the cache and leave its metadata behind.
    func hasFiles(in romsBaseURL: URL) -> Bool {
        let directory = fullPath(romsBaseURL: romsBaseURL)
        return files.contains { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0.fileName).path) }
    }

    fileprivate var disc: GameDisc? {
        files.lazy.compactMap { GameDisc(fileName: $0.fileName) }.first
    }
}
