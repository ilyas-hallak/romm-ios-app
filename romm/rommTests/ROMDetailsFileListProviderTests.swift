import Testing
@testable import romm

private final class RomDetailsClient: StubRommAPIClient, @unchecked Sendable {
    let details: DetailedRomSchema
    init(details: DetailedRomSchema) { self.details = details }
    override func getRomDetails(id: Int) async throws -> DetailedRomSchema { details }
}

@MainActor
struct ROMDetailsFileListProviderTests {

    private func files(of details: DetailedRomSchema) async throws -> [RomFileInfo] {
        try await ROMDetailsFileListProvider(apiClient: RomDetailsClient(details: details))
            .files(for: Rom(id: 1, name: "Quest", platformId: 1, urlCover: nil))
    }

    /// The folder name is no file, asking for it gets a ZIP of the whole game.
    @Test func aGameFolderListsItsFilesButNotTheFolder() async throws {
        let files = try await files(of: makeDetailedRom(id: 1, fsName: "Quest", files: [
            makeRomFile(id: 4, fileName: "Quest.gba"),
            makeRomFile(id: 5, fileName: "readme.txt")
        ]))

        #expect(files.map(\.fileName) == ["Quest.gba", "readme.txt"])
        #expect(files.map(\.serverFileId) == [4, 5])
    }

    @Test func theRomsOwnFileComesFirst() async throws {
        let files = try await files(of: makeDetailedRom(id: 1, fsName: "Quest.gba", files: [
            makeRomFile(id: 5, fileName: "Quest (Update).gba"),
            makeRomFile(id: 4, fileName: "Quest.gba")
        ]))

        #expect(files.map(\.fileName) == ["Quest.gba", "Quest (Update).gba"])
    }

    @Test func detailsWithoutFilesFallBackToTheNameOnTheServer() async throws {
        let files = try await files(of: makeDetailedRom(id: 1, fsName: "Quest.gba", files: []))

        #expect(files.map(\.fileName) == ["Quest.gba"])
        #expect(files.first?.serverFileId == nil)
    }
}
