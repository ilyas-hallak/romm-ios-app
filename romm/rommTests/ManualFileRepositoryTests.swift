import Foundation
import Testing
@testable import romm

@MainActor
struct ManualFileRepositoryTests {
    private let client = ManualStubClient()
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("manuals-\(UUID())", isDirectory: true)

    private func makeRepository(server: String = "https://a.example.com") -> ManualFileRepository {
        ManualFileRepository(apiClient: client, serverURL: { server }, directory: directory)
    }

    @Test func downloadsOnceAndReusesTheFile() async throws {
        let repository = makeRepository()
        let first = try await repository.manualFile(romId: 1) { _ in }
        let second = try await repository.manualFile(romId: 1) { _ in }

        #expect(first == second)
        #expect(client.downloadedPaths == ["assets/romm/resources/roms/1/1/manual/1.pdf"])
        #expect(try String(contentsOf: first, encoding: .utf8) == "pdf")
    }

    @Test func anotherServerGetsItsOwnFile() async throws {
        let first = try await makeRepository().manualFile(romId: 1) { _ in }
        let second = try await makeRepository(server: "https://b.example.com").manualFile(romId: 1) { _ in }
        #expect(first != second)
    }

    @Test func anOldFileStillOpensWhenTheServerIsGone() async throws {
        let repository = makeRepository()
        let file = try await repository.manualFile(romId: 1) { _ in }
        try FileManager.default.setAttributes([.modificationDate: Date.distantPast], ofItemAtPath: file.path)
        client.isOffline = true

        #expect(try await repository.manualFile(romId: 1) { _ in } == file)
        #expect(await repository.hasManual(romId: 1))
        #expect(await repository.hasManual(romId: 2) == false)
    }

    @Test func reportsAGameWithoutAManual() async {
        client.pathManual = nil
        let repository = makeRepository()
        #expect(await repository.hasManual(romId: 1) == false)
        await #expect(throws: ManualFileError.notAvailable) { try await repository.manualFile(romId: 1) { _ in } }
    }

    @Test func keepsOnlyTheNewestFiles() async throws {
        let repository = makeRepository()
        for romId in 1...7 { _ = try await repository.manualFile(romId: romId) { _ in } }
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).count == 5)
    }
}

private final class ManualStubClient: StubRommAPIClient {
    var pathManual: String? = "roms/1/1/manual/1.pdf"
    var isOffline = false
    private(set) var downloadedPaths: [String] = []

    override func getRomDetails(id: Int) async throws -> DetailedRomSchema {
        if isOffline { throw URLError(.notConnectedToInternet) }
        var details = makeDetailedRom(id: id, files: [])
        details.pathManual = pathManual
        return details
    }

    override func downloadFile(
        path: String, expectedSize: Int64, progressHandler: ((Int64, Int64, Double?) -> Void)?
    ) async throws -> URL {
        downloadedPaths.append(path)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("pdf".utf8).write(to: url)
        return url
    }
}
