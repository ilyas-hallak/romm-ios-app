//
//  RecordingLocalROMRepository.swift
//  rommTests
//
//  Shared in-memory PLocalROMRepository test double for LocalDeviceDetailViewModel
//  tests: records saves and recordPlayed batches without touching disk.
//

import Foundation
@testable import romm

final class RecordingLocalROMRepository: PLocalROMRepository, @unchecked Sendable {
    let romsBaseURL = FileManager.default.temporaryDirectory
    private(set) var savedROMIds: [Int] = []
    private(set) var recordPlayedBatches: [[Int: Date]] = []

    func getAllDownloadedROMs() throws -> [DownloadedROM] { [] }
    func getDownloadedROMsByPlatform() throws -> [String: [DownloadedROM]] { [:] }
    func getDownloadedROM(byId id: Int) throws -> DownloadedROM? { nil }
    func saveDownloadedROM(_ rom: DownloadedROM) throws { savedROMIds.append(rom.id) }
    func deleteDownloadedROM(_ rom: DownloadedROM) throws {}
    func getTotalDownloadedSize() throws -> Int64 { 0 }
    func getDownloadedROMsCount() throws -> Int { 0 }
    func recordPlayed(_ datesByRomId: [Int: Date]) throws {
        recordPlayedBatches.append(datesByRomId)
    }
}
