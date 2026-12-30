import Foundation

final class SavesRepository: PSavesRepository {
    private let logger = Logger.data
    private let apiClient: PRommAPIClient

    init(apiClient: PRommAPIClient) {
        self.apiClient = apiClient
    }

    func listServerSaves(romId: Int) async throws -> [SaveSchema] {
        try await apiClient.getSaves(romId: romId)
    }

    func uploadSave(romId: Int, emulator: String?, slot: String?, deviceId: String?, sessionId: String?, autocleanup: Bool?, overwrite: Bool?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> SaveSchema {
        logger.info("☁️ Uploading save romId=\(romId) emulator=\(emulator ?? "-") slot=\(slot ?? "-") device=\(deviceId ?? "-") size=\(fileData.count)")
        return try await apiClient.uploadSave(
            romId: romId,
            emulator: emulator,
            slot: slot,
            deviceId: deviceId,
            sessionId: sessionId,
            autocleanup: autocleanup,
            overwrite: overwrite,
            fileName: fileName,
            fileData: fileData,
            screenshotData: screenshotData
        )
    }

    func updateSave(id: Int, emulator: String?, deviceId: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> SaveSchema {
        logger.info("☁️ Updating save id=\(id) device=\(deviceId ?? "-") size=\(fileData.count)")
        return try await apiClient.updateSave(
            id: id,
            emulator: emulator,
            deviceId: deviceId,
            fileName: fileName,
            fileData: fileData,
            screenshotData: screenshotData
        )
    }

    func downloadSave(id: Int, deviceId: String?, sessionId: String?) async throws -> Data {
        logger.info("☁️ Downloading save id=\(id) device=\(deviceId ?? "-")")
        do {
            return try await apiClient.downloadSave(id: id, deviceId: deviceId, sessionId: sessionId)
        } catch APIClientError.invalidResponse(404, _) {
            // RomM before 4.7.0 has no such route and serves the bare file.
            return try await downloadSaveFile(id: id)
        }
    }

    private func downloadSaveFile(id: Int) async throws -> Data {
        let save = try await apiClient.get("api/saves/\(id)", responseType: SaveSchema.self)
        // Sent unescaped, with a timestamp that only defeats caches.
        let path = save.downloadPath.components(separatedBy: "?timestamp=")[0]
        guard let escaped = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
            throw APIClientError.invalidURL(path)
        }
        let data = try await apiClient.getBinary(escaped)
        // A missing file is answered with 200 and an error text.
        guard data.count == save.fileSizeBytes else {
            throw APIClientError.invalidResponse(404, "Save file not found")
        }
        return data
    }

    func deleteSaves(ids: [Int]) async throws {
        logger.info("☁️ Deleting saves \(ids)")
        try await apiClient.deleteSaves(ids: ids)
    }

    func confirmDownload(id: Int, deviceId: String) async throws -> SaveSchema {
        logger.info("☁️ Confirming download save id=\(id) device=\(deviceId)")
        return try await apiClient.confirmSaveDownloaded(id: id, deviceId: deviceId)
    }
}
