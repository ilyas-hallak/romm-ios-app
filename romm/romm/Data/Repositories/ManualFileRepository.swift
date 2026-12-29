//
//  ManualFileRepository.swift
//  romm
//

import Foundation
import CryptoKit

enum ManualFileError: LocalizedError {
    case notAvailable

    var errorDescription: String? {
        switch self {
        case .notAvailable: return String(localized: "There is no manual for this game on your server.")
        }
    }
}

@MainActor
final class ManualFileRepository: PManualFileRepository {
    private let apiClient: PRommAPIClient
    private let serverURL: () -> String?
    private let directory: URL
    private var lastReadPages: [Int: Int] = [:]

    /// After this the server is asked again, a manual can be replaced there.
    private static let maximumAge: TimeInterval = 24 * 60 * 60
    /// Manuals share the cache with the downloaded games, so only a few stay.
    private static let maximumFileCount = 5

    init(apiClient: PRommAPIClient, serverURL: @escaping () -> String?, directory: URL? = nil) {
        self.apiClient = apiClient
        self.serverURL = serverURL
        self.directory = directory
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Manuals", isDirectory: true)
    }

    func hasManual(romId: Int) async -> Bool {
        if FileManager.default.fileExists(atPath: localFile(romId: romId).path) { return true }
        return (try? await serverPath(romId: romId)) != nil
    }

    func manualFile(romId: Int, onProgress: @escaping @MainActor (Double?) -> Void) async throws -> URL {
        let file = localFile(romId: romId)
        if let age = age(of: file), age < Self.maximumAge { return file }
        do {
            try await download(romId: romId, to: file, onProgress: onProgress)
        } catch {
            // An older copy is better than none, offline for example.
            guard FileManager.default.fileExists(atPath: file.path) else { throw error }
        }
        return file
    }

    func discardManual(romId: Int) {
        try? FileManager.default.removeItem(at: localFile(romId: romId))
    }

    func lastReadPage(romId: Int) -> Int { lastReadPages[romId] ?? 0 }
    func setLastReadPage(_ page: Int, romId: Int) { lastReadPages[romId] = page }

    private func download(romId: Int, to file: URL, onProgress: @escaping @MainActor (Double?) -> Void) async throws {
        guard let path = try await serverPath(romId: romId) else { throw ManualFileError.notAvailable }
        let downloaded = try await apiClient.downloadFile(path: path, expectedSize: 0) { _, _, fraction in
            Task { @MainActor in onProgress(fraction) }
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: file)
        try FileManager.default.moveItem(at: downloaded, to: file)
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
        removeOldFiles()
    }

    private func serverPath(romId: Int) async throws -> String? {
        guard let path = try await apiClient.getRomDetails(id: romId).pathManual, !path.isEmpty else { return nil }
        return "assets/romm/resources/\(path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))"
    }

    /// Named after the server too, ROM ids repeat between servers.
    private func localFile(romId: Int) -> URL {
        let hash = SHA256.hash(data: Data((serverURL() ?? "").utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent("\(hash)-\(romId).pdf")
    }

    private func age(of file: URL) -> TimeInterval? {
        modificationDate(of: file).map { Date().timeIntervalSince($0) }
    }

    private func modificationDate(of file: URL) -> Date? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
        return attributes?[.modificationDate] as? Date
    }

    private func removeOldFiles() {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        files
            .sorted { (modificationDate(of: $0) ?? .distantPast) > (modificationDate(of: $1) ?? .distantPast) }
            .dropFirst(Self.maximumFileCount)
            .forEach { try? FileManager.default.removeItem(at: $0) }
    }
}
