import Foundation
import Testing
@testable import romm

/// Writes the fake ROM's file to a real, unique temp directory for
/// `downloadedIds`, so `isDownloaded`/`canPlay` can actually check for it on
/// disk the same way the real `LocalROMRepository` layout does. Toggle
/// `missingFileIds` to model tvOS purging the game's bytes while its
/// `.metadata.json` (what `getDownloadedROM` alone reflects) stays behind.
private final class FakeDownloadedROMs: PGetDownloadedROMUseCase {
    var downloadedIds: Set<Int> = []
    var missingFileIds: Set<Int> = []
    let baseURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    func execute(romId: Int) throws -> ResolvedDownloadedROM {
        guard downloadedIds.contains(romId) else { throw GetDownloadedROMError.notDownloaded }
        let fileName = "Test ROM.cue"
        let localDirectory = "PlayStation/Test ROM"
        let rom = DownloadedROM(
            id: romId, name: "Test ROM", platformName: "PlayStation", platformSlug: "psx",
            downloadedAt: Date(), totalSizeBytes: 0, localDirectory: localDirectory,
            files: [DownloadedROMFile(fileName: fileName, fileSizeBytes: 0)], urlCover: nil
        )
        if !missingFileIds.contains(romId) {
            let directory = baseURL.appendingPathComponent(localDirectory, isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: directory.appendingPathComponent(fileName).path, contents: Data())
        }
        return ResolvedDownloadedROM(rom: rom, baseURL: baseURL)
    }
}

private final class FakeROMFileResolver: PResolveROMFileUseCase {
    private(set) var allowedExtensions: Set<String>?

    func execute(rom: DownloadedROM, baseURL: URL, gameType: DeltaGameType) throws -> URL {
        Issue.record("tvOS never resolves through a DeltaCore game type")
        return baseURL
    }

    func execute(rom: DownloadedROM, baseURL: URL, allowedExtensions: Set<String>) throws -> URL {
        self.allowedExtensions = allowedExtensions
        return baseURL.appendingPathComponent("Crash Bandicoot (USA).cue")
    }
}

private struct FakeCoreAvailability: PLibretroCoreAvailability {
    var available: Set<LibretroCore>

    func isAvailable(_ core: LibretroCore) -> Bool { available.contains(core) }
}

private final class FakeGamepadFaceButtonPreference: PGamepadFaceButtonPreference {
    var isSwapped: Bool
    init(isSwapped: Bool = false) { self.isSwapped = isSwapped }
}

@MainActor
struct TVLibretroPlaybackHandlerTests {
    private let downloaded = FakeDownloadedROMs()
    private let resolver = FakeROMFileResolver()
    private let localROMs = RecordingLocalROMRepository()

    private func makeHandler(
        available: Set<LibretroCore> = [.pcsxRearmed],
        faceButtonPreference: PGamepadFaceButtonPreference? = nil
    ) -> TVLibretroPlaybackHandler {
        TVLibretroPlaybackHandler(
            getDownloadedROM: downloaded,
            resolveROMFile: resolver,
            platformCores: TVPlatformCores(availability: FakeCoreAvailability(available: available)),
            makeCloudSync: { _, _, _ in nil },
            recordLastPlayed: RecordLocalLastPlayedUseCase(localROMRepository: localROMs),
            faceButtonPreference: faceButtonPreference
        )
    }

    private func rom(id: Int = 1, slug: String = "psx") -> Rom {
        Rom(id: id, name: "Test", platformId: 0, platformSlug: slug)
    }

    @Test func aDownloadedRomWithABundledCoreCanBePlayed() {
        downloaded.downloadedIds = [1]
        #expect(makeHandler().canPlay(rom: rom()))
    }

    @Test func aRomThatIsNotOnTheDeviceCannotBePlayed() {
        let handler = makeHandler()
        #expect(!handler.isDownloaded(rom: rom()))
        #expect(!handler.canPlay(rom: rom()))
    }

    /// tvOS can purge a game's cached file while its `.metadata.json` stays
    /// behind; `GetDownloadedROMUseCase` alone would still report it as
    /// downloaded, so `isDownloaded`/`canPlay` must check the file itself.
    @Test func aRomWhoseFileWasPurgedByTheSystemIsNotConsideredDownloaded() {
        downloaded.downloadedIds = [1]
        downloaded.missingFileIds = [1]
        let handler = makeHandler()
        #expect(!handler.isDownloaded(rom: rom()))
        #expect(!handler.canPlay(rom: rom()))
    }

    /// Dreamcast maps to Flycast, which only ships for iOS.
    @Test func aPlatformWhoseCoreIsNotBundledCannotBePlayed() {
        downloaded.downloadedIds = [1]
        #expect(!makeHandler().canPlay(rom: rom(slug: "dc")))
        #expect(throws: TVPlaybackError.self) { try makeHandler().makePlayback(rom: rom(slug: "dc")) }
    }

    @Test func playbackResolvesTheFileForTheCore() throws {
        downloaded.downloadedIds = [1]

        let playback = try makeHandler().makePlayback(rom: rom())

        #expect(playback.core == .pcsxRearmed)
        #expect(playback.romId == 1)
        #expect(playback.romFileURL.lastPathComponent == "Crash Bandicoot (USA).cue")
        #expect(resolver.allowedExtensions == LibretroCore.pcsxRearmed.allowedExtensions)
        #expect(playback.sharesStatesWithIPhone)
    }

    @Test func theBatteryIsNamedAfterTheResolvedFile() throws {
        downloaded.downloadedIds = [1]
        var batteryFileName: String?
        let handler = TVLibretroPlaybackHandler(
            getDownloadedROM: downloaded,
            resolveROMFile: resolver,
            platformCores: TVPlatformCores(availability: FakeCoreAvailability(available: [.pcsxRearmed])),
            makeCloudSync: { _, _, name in
                batteryFileName = name
                return nil
            },
            recordLastPlayed: RecordLocalLastPlayedUseCase(localROMRepository: localROMs)
        )

        _ = try handler.makePlayback(rom: rom())

        #expect(batteryFileName == "Crash Bandicoot (USA).srm")
    }

    /// The face-button swap preference is app-wide, not per-ROM, but still has
    /// to reach the player through `TVPlayback`, the same way `cloudSync` does.
    @Test func playbackCarriesTheFaceButtonPreferenceThrough() throws {
        downloaded.downloadedIds = [1]
        let preference = FakeGamepadFaceButtonPreference(isSwapped: true)

        let playback = try makeHandler(faceButtonPreference: preference).makePlayback(rom: rom())

        #expect(playback.faceButtonPreference === preference)
        #expect(playback.faceButtonPreference?.isSwapped == true)
    }

    @Test func homeOnlyFlagsPlatformsWithABundledCore() {
        let cores = TVPlatformCores(availability: FakeCoreAvailability(available: [.pcsxRearmed, .gambatte]))
        #expect(cores.core(forPlatformSlug: "psx") == .pcsxRearmed)
        #expect(cores.core(forPlatformSlug: "gb") == .gambatte)
        #expect(cores.core(forPlatformSlug: "dc") == nil)
        #expect(cores.core(forPlatformSlug: nil) == nil)
    }

    @Test func startingAGameRecordsItAsPlayedAndCarriesTheResumeSlot() throws {
        downloaded.downloadedIds = [1]

        let playback = try makeHandler().makePlayback(rom: rom(), resumeSlot: 2)

        #expect(playback.resumeSlot == 2)
        #expect(localROMs.playedRomIds == [1])
    }

    @Test func aGameThatCannotStartIsNotRecordedAsPlayed() {
        downloaded.downloadedIds = [1]

        _ = try? makeHandler().makePlayback(rom: rom(slug: "dc"))

        #expect(localROMs.playedRomIds.isEmpty)
    }
}
