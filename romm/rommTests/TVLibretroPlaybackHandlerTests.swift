import Foundation
import Testing
@testable import romm

private final class FakeDownloadedROMs: PGetDownloadedROMUseCase {
    var downloadedIds: Set<Int> = []

    func execute(romId: Int) throws -> ResolvedDownloadedROM {
        guard downloadedIds.contains(romId) else { throw GetDownloadedROMError.notDownloaded }
        let rom = DownloadedROM(
            id: romId, name: "Test ROM", platformName: "PlayStation", platformSlug: "psx",
            downloadedAt: Date(), totalSizeBytes: 0, localDirectory: "", files: [], urlCover: nil
        )
        return ResolvedDownloadedROM(rom: rom, baseURL: URL(fileURLWithPath: "/tmp/roms"))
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

@MainActor
struct TVLibretroPlaybackHandlerTests {
    private let downloaded = FakeDownloadedROMs()
    private let resolver = FakeROMFileResolver()

    private func makeHandler(available: Set<LibretroCore> = [.pcsxRearmed]) -> TVLibretroPlaybackHandler {
        TVLibretroPlaybackHandler(
            getDownloadedROM: downloaded,
            resolveROMFile: resolver,
            platformCores: TVPlatformCores(availability: FakeCoreAvailability(available: available)),
            makeCloudSync: { _, _, _ in nil }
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
            }
        )

        _ = try handler.makePlayback(rom: rom())

        #expect(batteryFileName == "Crash Bandicoot (USA).srm")
    }

    @Test func homeOnlyFlagsPlatformsWithABundledCore() {
        let cores = TVPlatformCores(availability: FakeCoreAvailability(available: [.pcsxRearmed, .gambatte]))
        #expect(cores.core(forPlatformSlug: "psx") == .pcsxRearmed)
        #expect(cores.core(forPlatformSlug: "gb") == .gambatte)
        #expect(cores.core(forPlatformSlug: "dc") == nil)
        #expect(cores.core(forPlatformSlug: nil) == nil)
    }

    @Test func pspPlaysWithPPSSPPOnceTheCoreIsBundled() throws {
        downloaded.downloadedIds = [1]
        #expect(!makeHandler(available: [.pcsxRearmed]).canPlay(rom: rom(slug: "psp")))

        let playback = try makeHandler(available: [.ppsspp]).makePlayback(rom: rom(slug: "psp"))

        #expect(playback.core == .ppsspp)
        #expect(resolver.allowedExtensions == LibretroCore.ppsspp.allowedExtensions)
        // The iPhone plays PSP with PPSSPP too, so the TV can load its states.
        #expect(playback.sharesStatesWithIPhone)
    }
}
