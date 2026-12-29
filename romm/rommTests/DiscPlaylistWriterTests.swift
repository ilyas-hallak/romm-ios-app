import Foundation
import Testing
@testable import romm

struct DiscPlaylistWriterTests {
    private let extensions: Set<String> = ["bin", "cue", "chd", "m3u"]

    @Test func ordersTheDiscsByNumber() {
        let files = ["Game (Disc 2).chd", "Game (Disc 3).chd", "Game (Disc 1).chd", "readme.txt"]
        #expect(DiscPlaylistWriter.discs(among: files, allowedExtensions: extensions)
            == ["Game (Disc 1).chd", "Game (Disc 2).chd", "Game (Disc 3).chd"])
    }

    @Test func listsTheSheetsAndNotTheirTracks() {
        let files = [
            "Game (Disc 1) (Track 1).bin", "Game (Disc 1) (Track 2).bin", "Game (Disc 1).cue",
            "Game (Disc 2).bin", "Game (Disc 2).cue",
        ]
        #expect(DiscPlaylistWriter.discs(among: files, allowedExtensions: extensions)
            == ["Game (Disc 1).cue", "Game (Disc 2).cue"])
    }

    @Test(arguments: [
        ["Game (Disc 1).chd", "Game (Disc 2).chd", "Game.m3u"],
        ["Game (Track 1).bin", "Game (Track 2).bin", "Game.cue"],
        ["Game (Europe) (Disc 1).chd", "Game (USA) (Disc 2).chd"],
        ["Game (Disc 1) (Track 1).bin", "Game (Disc 1) (Track 2).bin"],
    ])
    func leavesOtherFoldersAlone(files: [String]) {
        #expect(DiscPlaylistWriter.discs(among: files, allowedExtensions: extensions).isEmpty)
    }

    @Test func writesFullPathsUnderTheFirstDiscsName() throws {
        let rom = DownloadedROM(
            id: 987_654, name: "Game", platformName: "PlayStation", platformSlug: "psx", downloadedAt: Date(),
            totalSizeBytes: 0, localDirectory: "PlayStation/Game",
            files: ["Game (Disc 2).chd", "Game (Disc 1).chd"].map { DownloadedROMFile(fileName: $0, fileSizeBytes: 1) },
            urlCover: nil
        )
        let writer = DiscPlaylistWriter(fileSystem: DefaultFileSystemService())
        let url = try #require(try writer.playlist(
            for: rom, baseURL: URL(fileURLWithPath: "/roms"), allowedExtensions: extensions
        ))
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        #expect(url.lastPathComponent == "Game (Disc 1).m3u")
        #expect(try String(contentsOf: url, encoding: .utf8)
            == "/roms/PlayStation/Game/Game (Disc 1).chd\n/roms/PlayStation/Game/Game (Disc 2).chd")
    }
}
