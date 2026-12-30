import Foundation
import Testing
@testable import romm

/// RomM before 4.7.0 has no route for a save's content.
struct SavesRepositoryTests {
    private final class OldServer: StubRommAPIClient, @unchecked Sendable {
        var file = Data([1, 2, 3])
        private(set) var requestedPath: String?

        override func downloadSave(id: Int, deviceId: String?, sessionId: String?) async throws -> Data {
            throw APIClientError.invalidResponse(404, "Not Found")
        }

        override func get<T: Codable>(_ path: String, responseType: T.Type) async throws -> T {
            #expect(path == "api/saves/5")
            let save = SaveSchema(
                id: 5, romId: 1, userId: 1, fileName: "My Game (EU).sav", fileNameNoTags: "", fileNameNoExt: "", fileExtension: "sav",
                filePath: "", fileSizeBytes: 3, fullPath: "",
                downloadPath: "/api/raw/assets/users/1/saves/gba/My Game (EU).sav?timestamp=2026-12-01 10:00:00+00:00",
                missingFromFs: false, createdAt: Date(), updatedAt: Date(), emulator: nil, screenshot: nil
            )
            return try #require(save as? T)
        }

        override func getBinary(_ path: String) async throws -> Data {
            requestedPath = path
            return file
        }
    }

    @Test func theBareFileIsReadFromAnOldServer() async throws {
        let server = OldServer()

        let data = try await SavesRepository(apiClient: server).downloadSave(id: 5, deviceId: nil, sessionId: nil)

        #expect(data == Data([1, 2, 3]))
        let path = try #require(server.requestedPath)
        #expect(path == "/api/raw/assets/users/1/saves/gba/My%20Game%20(EU).sav")
    }

    /// It answers with 200 and a text when the file is gone.
    @Test func anErrorTextIsNotTakenForASave() async throws {
        let server = OldServer()
        server.file = Data(#"{"status_code":404,"detail":"Asset not found"}"#.utf8)

        await #expect(throws: APIClientError.self) {
            try await SavesRepository(apiClient: server).downloadSave(id: 5, deviceId: nil, sessionId: nil)
        }
    }
}
