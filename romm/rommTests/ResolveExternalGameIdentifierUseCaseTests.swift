import Testing
import Foundation
@testable import romm

/// Stands in for the real resolver so the tests do not need a ROM library on
/// disk. `resolvedURL` is whatever the resolver would have unpacked.
private final class FakeROMFileResolver: PROMFileResolver, @unchecked Sendable {
    var resolvedURL: URL?
    var error: Error?
    private(set) var requestedGameType: DeltaGameType?

    func resolve(rom: DownloadedROM, baseURL: URL, gameType: DeltaGameType) throws -> URL {
        requestedGameType = gameType
        if let error { throw error }
        guard let resolvedURL else { throw ROMFileResolverError.noMatchingExtension(found: []) }
        return resolvedURL
    }

    func resolve(rom: DownloadedROM, baseURL: URL, allowedExtensions: Set<String>) throws -> URL {
        if let error { throw error }
        guard let resolvedURL else { throw ROMFileResolverError.noMatchingExtension(found: []) }
        return resolvedURL
    }
}

private func makeROM(
    platformSlug: String = "gba",
    fileNames: [String] = ["Game.gba"]
) -> DownloadedROM {
    DownloadedROM(
        id: 1,
        name: "Game",
        platformName: "Game Boy Advance",
        platformSlug: platformSlug,
        downloadedAt: Date(timeIntervalSince1970: 0),
        totalSizeBytes: 0,
        localDirectory: "gba/Game",
        files: fileNames.map { DownloadedROMFile(fileName: $0, fileSizeBytes: 0) },
        urlCover: nil
    )
}

struct ResolveExternalGameIdentifierUseCaseTests {

    private let baseURL = URL(fileURLWithPath: "/tmp/roms")

    // MARK: - File name targets

    /// RetroArch starts a file by path with the first core that claims its
    /// extension, and a dozen cores claim `zip`. The unpacked ROM's own
    /// extension leads it to the right one (#229).
    @Test func retroArchGetsTheUnpackedROMForAPlatformTheBuiltInEnginesKnow() async throws {
        let resolver = FakeROMFileResolver()
        resolver.resolvedURL = URL(fileURLWithPath: "/tmp/unzipped/Game.gba")
        let useCase = ResolveExternalGameIdentifierUseCase(resolver: resolver)

        let handoff = try await useCase.execute(
            rom: makeROM(fileNames: ["Game.zip"]),
            baseURL: baseURL,
            emulator: RetroArchExternalEmulator()
        )

        #expect(handoff.gameIdentifier == "Game.gba")
        #expect(handoff.unpackedROMURL == resolver.resolvedURL)
        #expect(resolver.requestedGameType == .gba)
    }

    /// Arcade cores need the zip itself, and nothing is known about other
    /// platforms' files, so those go over exactly as stored.
    @Test func retroArchGetsOtherPlatformsAsStoredWithoutTouchingDisk() async throws {
        let resolver = FakeROMFileResolver()
        let useCase = ResolveExternalGameIdentifierUseCase(resolver: resolver)

        let handoff = try await useCase.execute(
            rom: makeROM(platformSlug: "arcade", fileNames: ["sf2.zip"]),
            baseURL: baseURL,
            emulator: RetroArchExternalEmulator()
        )

        #expect(handoff.gameIdentifier == "sf2.zip")
        #expect(handoff.unpackedROMURL == nil)
        #expect(resolver.requestedGameType == nil)
    }

    /// Disc-based ROMs ship a playlist next to the data tracks, and that is the
    /// file an emulator has to be pointed at. A raw .bin boots nothing.
    @Test func prefersAPlaylistOverASheetOverTheFirstFile() async throws {
        let useCase = ResolveExternalGameIdentifierUseCase(resolver: FakeROMFileResolver())

        let withPlaylist = try await useCase.execute(
            rom: makeROM(platformSlug: "ps", fileNames: ["Game (Disc 1).bin", "Game.cue", "Game.m3u"]),
            baseURL: baseURL,
            emulator: RetroArchExternalEmulator()
        )
        #expect(withPlaylist.gameIdentifier == "Game.m3u")

        let withSheet = try await useCase.execute(
            rom: makeROM(platformSlug: "ps", fileNames: ["Game (Disc 1).bin", "Game.cue"]),
            baseURL: baseURL,
            emulator: RetroArchExternalEmulator()
        )
        #expect(withSheet.gameIdentifier == "Game.cue")

        let plain = try await useCase.execute(
            rom: makeROM(platformSlug: "ps", fileNames: ["Game.chd"]),
            baseURL: baseURL,
            emulator: RetroArchExternalEmulator()
        )
        #expect(plain.gameIdentifier == "Game.chd")
    }

    @Test func reportsAROMWithoutAnyFiles() async {
        let useCase = ResolveExternalGameIdentifierUseCase(resolver: FakeROMFileResolver())

        await #expect(throws: ExternalGameIdentifierError.self) {
            try await useCase.execute(
                rom: makeROM(platformSlug: "ps", fileNames: []),
                baseURL: baseURL,
                emulator: RetroArchExternalEmulator()
            )
        }
    }

    // MARK: - Content hash targets

    @Test func deltaGetsTheSHA1OfTheResolvedFile() async throws {
        let romURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ResolveIdentifierTests-\(UUID().uuidString).gba")
        try Data("abc".utf8).write(to: romURL)
        defer { try? FileManager.default.removeItem(at: romURL) }

        let resolver = FakeROMFileResolver()
        resolver.resolvedURL = romURL
        let useCase = ResolveExternalGameIdentifierUseCase(resolver: resolver)

        let handoff = try await useCase.execute(
            rom: makeROM(),
            baseURL: baseURL,
            emulator: DeltaExternalEmulator()
        )

        #expect(handoff.gameIdentifier == "a9993e364706816aba3e25717850c26c9cd0d89d")
        // Delta has to receive exactly the file that was hashed.
        #expect(handoff.unpackedROMURL == romURL)
        #expect(resolver.requestedGameType == .gba)
    }

    /// Provenance addresses a game by MD5 rather than SHA-1, over the same file
    /// it is handed. A hash of the archive would point the deep link at something
    /// Provenance never imported.
    @Test func provenanceGetsTheMD5OfTheResolvedFile() async throws {
        let romURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ResolveIdentifierTests-\(UUID().uuidString).gba")
        try Data("abc".utf8).write(to: romURL)
        defer { try? FileManager.default.removeItem(at: romURL) }

        let resolver = FakeROMFileResolver()
        resolver.resolvedURL = romURL
        let useCase = ResolveExternalGameIdentifierUseCase(resolver: resolver)

        let handoff = try await useCase.execute(
            rom: makeROM(),
            baseURL: baseURL,
            emulator: ProvenanceExternalEmulator()
        )

        #expect(handoff.gameIdentifier == "900150983cd24fb0d6963f7d28e17f72")
        // Provenance has to receive exactly the file that was hashed.
        #expect(handoff.unpackedROMURL == romURL)
        #expect(resolver.requestedGameType == .gba)
    }

    /// Delta only runs the systems DeltaGameType covers. Saying so beats handing
    /// the ROM over and having Delta silently refuse the deep link later.
    @Test func rejectsAPlatformTheEmulatorCannotPlay() async {
        let resolver = FakeROMFileResolver()
        let useCase = ResolveExternalGameIdentifierUseCase(resolver: resolver)

        await #expect(throws: ExternalGameIdentifierError.self) {
            try await useCase.execute(
                rom: makeROM(platformSlug: "ps", fileNames: ["Game.cue"]),
                baseURL: baseURL,
                emulator: DeltaExternalEmulator()
            )
        }
        #expect(resolver.requestedGameType == nil)
    }

    @Test func propagatesAResolverFailure() async {
        let resolver = FakeROMFileResolver()
        resolver.error = ROMFileResolverError.noMatchingExtension(found: [])
        let useCase = ResolveExternalGameIdentifierUseCase(resolver: resolver)

        await #expect(throws: (any Error).self) {
            try await useCase.execute(
                rom: makeROM(),
                baseURL: baseURL,
                emulator: DeltaExternalEmulator()
            )
        }
    }

    // MARK: - PS1 (no DeltaGameType, falls back to the emulator's own extensions)

    /// PSX has no `DeltaGameType`, so a PS1 ROM only resolves through Manic's own
    /// `romExtensions`. RomM mostly ships PS1 as a single `.chd` or `.pbp` file,
    /// both of which are one self-contained disc image, so hashing that one file
    /// is exactly what Manic itself hashes on import. Uses the real resolver and
    /// real files on disk, since the point is the extension lookup, not a stub.
    @Test(arguments: ["chd", "pbp"])
    func manicResolvesASingleFilePS1Disc(fileExtension: String) async throws {
        let directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ResolveIdentifierTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let romURL = directory.appendingPathComponent("Game.\(fileExtension)")
        try Data("disc image bytes".utf8).write(to: romURL)

        let rom = DownloadedROM(
            id: 1,
            name: "Game",
            platformName: "PlayStation",
            platformSlug: "psx",
            downloadedAt: Date(timeIntervalSince1970: 0),
            totalSizeBytes: 0,
            localDirectory: "",
            files: [DownloadedROMFile(fileName: "Game.\(fileExtension)", fileSizeBytes: 0)],
            urlCover: nil
        )
        let useCase = ResolveExternalGameIdentifierUseCase(
            resolver: ROMFileResolver(fileSystem: DefaultFileSystemService())
        )

        let handoff = try await useCase.execute(rom: rom, baseURL: directory, emulator: ManicEmuExternalEmulator())

        #expect(!handoff.gameIdentifier.isEmpty)
        // Manic has to receive exactly the file it hashed.
        #expect(handoff.unpackedROMURL == romURL)
    }
}
