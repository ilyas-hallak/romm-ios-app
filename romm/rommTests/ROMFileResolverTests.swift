import Testing
import Foundation
@testable import romm

/// Answers "yes" for whatever paths the test declares present, so the resolver
/// can be exercised without touching the disk.
private final class StubFileSystem: PFileSystemService {
    var presentFileNames: Set<String> = []
    var fileSizes: [String: Int] = [:]

    func fileExists(at url: URL) -> Bool { presentFileNames.contains(url.lastPathComponent) }
    func fileSize(at url: URL) -> Int? { fileSizes[url.lastPathComponent] }
    func firstBytes(of url: URL, count: Int) -> Data? { nil }
    func documentsDirectory() -> URL { URL(fileURLWithPath: "/tmp") }
    func cachesDirectory() -> URL { URL(fileURLWithPath: "/tmp") }
    func createDirectory(at url: URL, withIntermediateDirectories: Bool) throws {}
    func contentsOfDirectory(at url: URL, skipHidden: Bool) throws -> [URL] { [] }
    func removeItem(at url: URL) throws {}
    func moveItem(at source: URL, to destination: URL) throws {}
    func write(_ data: Data, to url: URL) throws {}
}

struct ROMFileResolverTests {

    private func makeROM(files: [String]) -> DownloadedROM {
        DownloadedROM(
            id: 1, name: "Test", platformName: "Game Boy Advance",
            platformSlug: "gba", downloadedAt: Date(), totalSizeBytes: 0,
            localDirectory: "rom1",
            files: files.map {
                DownloadedROMFile(id: UUID(), fileName: $0, fileSizeBytes: 0, md5Hash: nil)
            },
            urlCover: nil
        )
    }

    @Test func picksGBAExtension() throws {
        let rom = makeROM(files: ["readme.txt", "Game.gba"])
        let fileSystem = StubFileSystem()
        fileSystem.presentFileNames = ["Game.gba"]
        let resolver = ROMFileResolver(fileSystem: fileSystem)
        let url = try resolver.resolve(rom: rom, baseURL: URL(fileURLWithPath: "/tmp"), gameType: .gba)
        #expect(url.lastPathComponent == "Game.gba")
    }

    @Test(arguments: [
        (["Game (Track 1).bin", "Game (Track 2).bin", "Game.cue"], "Game.cue"),
        (["Disc 1.cue", "Disc 1.bin", "Game.m3u"], "Game.m3u"),
        (["Game.bin", "readme.txt"], "Game.bin")
    ])
    func loadsADiscByItsSheet(files: [String], expected: String) throws {
        let fileSystem = StubFileSystem()
        fileSystem.presentFileNames = Set(files)
        let url = try ROMFileResolver(fileSystem: fileSystem).resolve(
            rom: makeROM(files: files),
            baseURL: URL(fileURLWithPath: "/tmp"),
            allowedExtensions: ["bin", "cue", "m3u"]
        )
        #expect(url.lastPathComponent == expected)
    }

    @Test func throwsWhenNoMatch() {
        let rom = makeROM(files: ["readme.txt"])
        let resolver = ROMFileResolver(fileSystem: StubFileSystem())
        #expect(throws: ROMFileResolverError.self) {
            _ = try resolver.resolve(rom: rom, baseURL: URL(fileURLWithPath: "/tmp"), gameType: .gba)
        }
    }

    @Test func allowsGBAFileAtExactly32MB() throws {
        let rom = makeROM(files: ["Game.gba"])
        let fileSystem = StubFileSystem()
        fileSystem.presentFileNames = ["Game.gba"]
        fileSystem.fileSizes = ["Game.gba": 33_554_432]
        let resolver = ROMFileResolver(fileSystem: fileSystem)
        let url = try resolver.resolve(rom: rom, baseURL: URL(fileURLWithPath: "/tmp"), gameType: .gba)
        #expect(url.lastPathComponent == "Game.gba")
    }

    @Test func throwsWhenGBAFileExceeds32MB() {
        let rom = makeROM(files: ["Game.gba"])
        let fileSystem = StubFileSystem()
        fileSystem.presentFileNames = ["Game.gba"]
        fileSystem.fileSizes = ["Game.gba": 33_554_433]
        let resolver = ROMFileResolver(fileSystem: fileSystem)
        #expect(throws: ROMFileResolverError.self) {
            _ = try resolver.resolve(rom: rom, baseURL: URL(fileURLWithPath: "/tmp"), gameType: .gba)
        }
    }

    @Test func doesNotRejectLargeNonGBAFile() throws {
        let rom = makeROM(files: ["Game.smc"])
        let fileSystem = StubFileSystem()
        fileSystem.presentFileNames = ["Game.smc"]
        fileSystem.fileSizes = ["Game.smc": 100_000_000]
        let resolver = ROMFileResolver(fileSystem: fileSystem)
        let url = try resolver.resolve(rom: rom, baseURL: URL(fileURLWithPath: "/tmp"), gameType: .snes)
        #expect(url.lastPathComponent == "Game.smc")
    }
}

/// Runs on real files, the damage these cases are about is in the file content.
struct ROMFileResolverDamagedFileTests {

    private let baseURL: URL
    private let resolver = ROMFileResolver(fileSystem: DefaultFileSystemService())
    private let gameName = "Game-\(UUID().uuidString)"

    init() throws {
        baseURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ROMFileResolverTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: baseURL.appendingPathComponent("rom"),
            withIntermediateDirectories: true
        )
    }

    private func store(_ data: Data, as fileName: String) throws -> DownloadedROM {
        try data.write(to: baseURL.appendingPathComponent("rom/\(fileName)"))
        return DownloadedROM(
            id: 1, name: gameName, platformName: "Game Boy Advance",
            platformSlug: "gba", downloadedAt: Date(), totalSizeBytes: 0,
            localDirectory: "rom",
            files: [DownloadedROMFile(fileName: fileName, fileSizeBytes: Int64(data.count))],
            urlCover: nil
        )
    }

    /// Holds `Game.gba` with the bytes 2E 00 00 EA.
    private static let gameArchive = Data(base64Encoded: "UEsDBBQAAAAAAAAAIQB3DHYhBAAAAAQAAAAIAAAAR2FtZS5nYmEuAADqUEsBAhQDFAAAAAAAAAAhAHcMdiEEAAAABAAAAAgAAAAAAAAAAAAAAIABAAAAAEdhbWUuZ2JhUEsFBgAAAAABAAEANgAAACoAAAAAAA==")!
    /// Holds nothing but `patch.ips`.
    private static let patchArchive = Data(base64Encoded: "UEsDBBQAAAAAAAAAIQAb3wWlAQAAAAEAAAAJAAAAcGF0Y2guaXBzAVBLAQIUAxQAAAAAAAAAIQAb3wWlAQAAAAEAAAAJAAAAAAAAAAAAAACAAQAAAABwYXRjaC5pcHNQSwUGAAAAAAEAAQA3AAAAKAAAAAAA")!

    private func errorMessage(resolving rom: DownloadedROM) -> String? {
        do {
            _ = try resolver.resolve(rom: rom, baseURL: baseURL, gameType: .gba)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    @Test func refusesAnEmptyFile() throws {
        let rom = try store(Data(), as: "Game.gba")
        #expect(errorMessage(resolving: rom)?.contains("\"Game.gba\" is damaged") == true)
    }

    /// What older versions stored for every file of a game in a folder.
    @Test func refusesAZipStoredUnderTheNameOfAGame() throws {
        let rom = try store(Self.gameArchive, as: "Game.gba")
        #expect(errorMessage(resolving: rom)?.contains("\"Game.gba\" is damaged") == true)
    }

    @Test func acceptsAnIntactFile() throws {
        let rom = try store(Data([0x2E, 0, 0, 0xEA]), as: "Game.gba")
        #expect(errorMessage(resolving: rom) == nil)
    }

    @Test func unpacksAGameFromARealArchive() throws {
        let rom = try store(Self.gameArchive, as: "\(gameName).zip")
        let url = try resolver.resolve(rom: rom, baseURL: baseURL, gameType: .gba)
        #expect(url.lastPathComponent == "Game.gba")
        #expect(try Data(contentsOf: url) == Data([0x2E, 0, 0, 0xEA]))
    }

    /// Older versions could leave an empty file behind when unpacking was cut off.
    @Test func unpacksAgainWhenTheCachedGameIsEmpty() throws {
        let rom = try store(Self.gameArchive, as: "\(gameName).zip")
        let cached = try resolver.resolve(rom: rom, baseURL: baseURL, gameType: .gba)
        let save = cached.deletingPathExtension().appendingPathExtension("sav")
        try Data().write(to: cached)
        try Data([1]).write(to: save)

        let url = try resolver.resolve(rom: rom, baseURL: baseURL, gameType: .gba)

        #expect(try Data(contentsOf: url) == Data([0x2E, 0, 0, 0xEA]))
        #expect(try Data(contentsOf: save) == Data([1]))
    }

    @Test func namesWhatAnArchiveWithoutAGameContains() throws {
        let rom = try store(Self.patchArchive, as: "\(gameName).zip")
        let message = try #require(errorMessage(resolving: rom))
        #expect(message.contains("contains no GBA game"))
        #expect(message.contains("patch.ips"))
    }
}
