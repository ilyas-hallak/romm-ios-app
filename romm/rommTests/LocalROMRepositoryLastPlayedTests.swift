//
//  LocalROMRepositoryLastPlayedTests.swift
//  rommTests
//

import Testing
import Foundation
@testable import romm

struct LocalROMRepositoryLastPlayedTests {

    private func makeRepository() -> (LocalROMRepository, URL) {
        let baseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("LocalROMRepositoryLastPlayedTests-\(UUID().uuidString)", isDirectory: true)
        return (LocalROMRepository(romsBaseURL: baseURL), baseURL)
    }

    private func rom(id: Int, name: String) -> DownloadedROM {
        DownloadedROM(
            id: id,
            name: name,
            platformName: "Game Boy",
            platformSlug: "gb",
            downloadedAt: Date(),
            totalSizeBytes: 0,
            localDirectory: "Game Boy/\(name)",
            files: [],
            urlCover: nil,
            lastPlayedAt: nil
        )
    }

    @Test func recordPlayedStampsLastPlayedAt() throws {
        let (repository, baseURL) = makeRepository()
        defer { try? FileManager.default.removeItem(at: baseURL) }
        let rom = rom(id: 1, name: "Pokemon Red")
        try repository.saveDownloadedROM(rom)

        try repository.recordPlayed(romId: 1)

        let reloaded = try repository.getDownloadedROM(byId: 1)
        #expect(reloaded?.lastPlayedAt != nil)
    }

    @Test func recordPlayedForAnUnknownIdDoesNothing() throws {
        let (repository, baseURL) = makeRepository()
        defer { try? FileManager.default.removeItem(at: baseURL) }

        try repository.recordPlayed(romId: 999)

        let all = try repository.getAllDownloadedROMs()
        #expect(all.isEmpty)
    }

    @Test func batchRecordPlayedStampsOnlyROMsStillOnDisk() throws {
        let (repository, baseURL) = makeRepository()
        defer { try? FileManager.default.removeItem(at: baseURL) }
        try repository.saveDownloadedROM(rom(id: 1, name: "Pokemon Red"))
        let missingROMDirectory = baseURL.appendingPathComponent("Game Boy/Pokemon Blue", isDirectory: true)
        let date = Date(timeIntervalSince1970: 500)

        try repository.recordPlayed([1: date, 999: date])

        let reloaded = try repository.getDownloadedROM(byId: 1)
        #expect(reloaded?.lastPlayedAt == date)
        #expect(!FileManager.default.fileExists(atPath: missingROMDirectory.path))
        #expect(try repository.getAllDownloadedROMs().count == 1)
    }

    @Test func batchRecordPlayedWithEmptyInputDoesNothing() throws {
        let (repository, baseURL) = makeRepository()
        defer { try? FileManager.default.removeItem(at: baseURL) }
        try repository.saveDownloadedROM(rom(id: 1, name: "Pokemon Red"))

        try repository.recordPlayed([:])

        let reloaded = try repository.getDownloadedROM(byId: 1)
        #expect(reloaded?.lastPlayedAt == nil)
    }

    @Test func metadataWithoutLastPlayedKeyStillLoads() throws {
        let (repository, baseURL) = makeRepository()
        defer { try? FileManager.default.removeItem(at: baseURL) }

        let romDirectory = baseURL.appendingPathComponent("Game Boy/Pokemon Blue", isDirectory: true)
        try FileManager.default.createDirectory(at: romDirectory, withIntermediateDirectories: true)

        let formatter = ISO8601DateFormatter()
        let downloadedAt = formatter.string(from: Date())
        let json = """
        {
            "romId": 2,
            "romName": "Pokemon Blue",
            "platformName": "Game Boy",
            "platformSlug": "gb",
            "downloadedAt": "\(downloadedAt)",
            "files": [],
            "urlCover": null
        }
        """
        try json.write(
            to: romDirectory.appendingPathComponent(".metadata.json"),
            atomically: true,
            encoding: .utf8
        )

        let all = try repository.getAllDownloadedROMs()

        #expect(all.count == 1)
        #expect(all.first?.lastPlayedAt == nil)
    }
}
