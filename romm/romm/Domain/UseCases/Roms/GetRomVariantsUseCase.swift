//
//  GetRomVariantsUseCase.swift
//  romm
//

import Foundation

/// Finds the files that belong to the same game as a ROM, the ROM itself included.
class GetRomVariantsUseCase {
    private let romsRepository: PRomsRepository
    private let localROMRepository: PLocalROMRepository

    init(romsRepository: PRomsRepository, localROMRepository: PLocalROMRepository) {
        self.romsRepository = romsRepository
        self.localROMRepository = localROMRepository
    }

    /// Everything on the server, plus downloads the server no longer lists.
    func execute(rom: Rom, siblingIds: [Int]) async throws -> [Rom] {
        guard !siblingIds.isEmpty else { return downloaded(for: rom) }

        let wantedIds = Set(siblingIds + [rom.id])
        // An older server ignores the id filter and returns unrelated ROMs.
        let onServer = try await romsRepository.getRoms(byIds: Array(wantedIds))
            .filter { wantedIds.contains($0.id) }
        let onServerIds = Set(onServer.map(\.id))
        let onlyLocal = downloaded(for: rom).filter { !onServerIds.contains($0.id) }
        return onServer + onlyLocal
    }

    /// What can be told without a server: the ROM and its downloaded siblings.
    func downloaded(for rom: Rom) -> [Rom] {
        let allDownloads = (try? localROMRepository.getAllDownloadedROMs()) ?? []
        let ownSiblingIds = allDownloads.first { $0.id == rom.id }?.siblingIds ?? []
        let siblingIds = Set(rom.siblingIds + ownSiblingIds)
        let siblings = allDownloads.filter {
            $0.id != rom.id && (siblingIds.contains($0.id) || $0.siblingIds?.contains(rom.id) == true)
        }
        return [rom] + siblings.map { $0.toRom() }
    }
}
