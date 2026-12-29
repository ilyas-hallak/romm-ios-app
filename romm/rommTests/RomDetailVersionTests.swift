import Testing
import Foundation
@testable import romm

/// Every version of a game is a ROM of its own on the server. Picking one on
/// the detail screen has to change the id that downloads and saves go by.
@MainActor
struct RomDetailVersionTests {
    private let roms = VersionRoms()
    private let original = Rom(id: 1, name: "Game", platformId: 1, platformSlug: "gba")

    private func makeViewModel(downloadedIds: Set<Int> = []) -> RomDetailViewModel {
        RomDetailViewModel(factory: MockDependencyFactory(
            romsRepository: roms,
            localROMRepository: DownloadedIds(ids: downloadedIds)
        ))
    }

    @Test func thePickedVersionCarriesItsOwnId() async {
        let viewModel = makeViewModel()
        #expect(viewModel.selectedVersion(of: original).id == 1)

        await viewModel.loadRomDetails(romId: 1)
        await viewModel.switchToSibling(2)

        let picked = viewModel.selectedVersion(of: original)
        #expect(picked.id == 2)
        #expect(picked.fileName == "Game (2).gba")
        #expect(picked.siblingIds == [1])
        #expect(picked.platformSlug == "gba")
    }

    @Test func switchingBackSelectsTheOriginalAgain() async {
        let viewModel = makeViewModel()
        await viewModel.loadRomDetails(romId: 1)
        await viewModel.switchToSibling(2)

        await viewModel.switchToSibling(nil)

        #expect(viewModel.selectedVersion(of: original).id == 1)
    }

    @Test func aVersionThatFailsToLoadLeavesTheSelectionAlone() async {
        let viewModel = makeViewModel()
        await viewModel.loadRomDetails(romId: 1)

        await viewModel.switchToSibling(99)

        #expect(viewModel.selectedVersion(of: original).id == 1)
    }

    @Test func theDownloadStateFollowsThePickedVersion() async {
        let viewModel = makeViewModel(downloadedIds: [1])
        await viewModel.loadRomDetails(romId: 1)
        #expect(viewModel.isDownloaded)

        await viewModel.switchToSibling(2)
        #expect(!viewModel.isDownloaded)

        await viewModel.switchToSibling(nil)
        #expect(viewModel.isDownloaded)
    }

    @Test func theManualOfTheOtherVersionIsNotShown() async {
        let viewModel = makeViewModel()
        await viewModel.loadRomDetails(romId: 1)
        viewModel.manualPDFData = Data([1])

        await viewModel.switchToSibling(2)

        #expect(viewModel.manualPDFData == nil)
    }
}

private final class DownloadedIds: PLocalROMRepository, @unchecked Sendable {
    private let ids: Set<Int>
    init(ids: Set<Int>) { self.ids = ids }

    var romsBaseURL: URL { FileManager.default.temporaryDirectory }
    func getAllDownloadedROMs() throws -> [DownloadedROM] { ids.map(download) }
    func getDownloadedROMsByPlatform() throws -> [String: [DownloadedROM]] { [:] }
    func getDownloadedROM(byId id: Int) throws -> DownloadedROM? { ids.contains(id) ? download(id) : nil }
    func saveDownloadedROM(_ rom: DownloadedROM) throws {}
    func deleteDownloadedROM(_ rom: DownloadedROM) throws {}
    func getTotalDownloadedSize() throws -> Int64 { 0 }
    func getDownloadedROMsCount() throws -> Int { ids.count }

    private func download(_ id: Int) -> DownloadedROM {
        DownloadedROM(id: id, name: "Game", platformName: "", platformSlug: "gba", downloadedAt: Date(),
                      totalSizeBytes: 0, localDirectory: "", files: [], urlCover: nil)
    }
}

/// Serves two versions of one game, ids 1 and 2.
private final class VersionRoms: PRomsRepository {
    func getRomDetails(id: Int) async throws -> RomDetails {
        guard [1, 2].contains(id) else { throw FakeAPIError() }
        let other = 3 - id
        return RomDetails(
            id: id, name: "Game", fsName: "Game (\(id)).gba", platformId: 1, platformDisplayName: "GBA",
            siblings: [SiblingRom(id: other, name: "Game", fsNameNoTags: "Game", fsNameNoExt: "Game (\(other))", sortComparator: "game")]
        )
    }

    func isRomFavorite(romId: Int) async throws -> Bool { false }
    func toggleRomFavorite(romId: Int, isFavorite: Bool) async throws {}
    func updateLastPlayed(romId: Int) async throws {}
    func searchRoms(query: String) async throws -> [Rom] { [] }
    func searchRomsLegacy(query: String) async throws -> [Rom] { [] }
    func getRoms(byIds romIds: [Int]) async throws -> [Rom] { [] }
    func getRecommendations(limit: Int) async throws -> [Recommendation] { [] }

    func getRoms(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, char: String?, orderBy: String?, orderDir: String?, collectionId: Int?) async throws -> PaginatedRomsResponse {
        fatalError("not used in these tests")
    }

    func getRomsWithFilters(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, char: String?, orderBy: String?, orderDir: String?, collectionId: Int?, filters: RomFilters) async throws -> PaginatedRomsResponse {
        fatalError("not used in these tests")
    }
}
