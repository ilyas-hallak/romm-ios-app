import Foundation
import Testing
@testable import romm

private final class FakeFileSystem: PFileSystemService {
    var presentFileNames: Set<String> = []
    private(set) var writtenFileNames: [String] = []

    func fileExists(at url: URL) -> Bool { presentFileNames.contains(url.lastPathComponent) }
    func fileSize(at url: URL) -> Int? { nil }
    func firstBytes(of url: URL, count: Int) -> Data? { nil }
    func moveItem(at source: URL, to destination: URL) throws {}
    func documentsDirectory() -> URL { URL(fileURLWithPath: "/tmp/LibretroBIOSRequirementTests") }
    func cachesDirectory() -> URL { documentsDirectory() }
    func createDirectory(at url: URL, withIntermediateDirectories: Bool) throws {}
    func contentsOfDirectory(at url: URL, skipHidden: Bool) throws -> [URL] { [] }
    func removeItem(at url: URL) throws {}
    func write(_ data: Data, to url: URL) throws { writtenFileNames.append(url.lastPathComponent) }
}

private func makeFirmware(id: Int, fileName: String) -> FirmwareSchema {
    FirmwareSchema(
        id: id, fileName: fileName, fileNameNoTags: fileName, fileNameNoExt: fileName,
        fileExtension: "", filePath: fileName, fileSizeBytes: 1024, fullPath: fileName,
        isVerified: true, crcHash: "", md5Hash: "", sha1Hash: "", missingFromFs: false,
        createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 0)
    )
}

/// Sega CD and PC Engine CD share a core with cartridge formats that need no
/// BIOS at all (Genesis Plus GX also plays Genesis/SMS, Beetle PCE Fast also
/// plays plain HuCards). The gate must only fire for the CD platform.
struct LibretroBIOSRequirementCDGatingTests {
    @Test func segaCDNeedsOneOfTheRegionBIOSFiles() {
        #expect(LibretroBIOSRequirement.atLeastOneOfFileNames(for: .genesisPlusGX, platformSlug: "segacd")
            == ["bios_CD_U.bin", "bios_CD_E.bin", "bios_CD_J.bin"])
    }

    @Test func plainSegaCartridgesHaveNoBIOSGate() {
        #expect(LibretroBIOSRequirement.atLeastOneOfFileNames(for: .genesisPlusGX, platformSlug: "sms") == nil)
        #expect(LibretroBIOSRequirement.atLeastOneOfFileNames(for: .genesisPlusGX, platformSlug: "genesis") == nil)
    }

    @Test func pcEngineCDNeedsTheSystemCard() {
        #expect(LibretroBIOSRequirement.atLeastOneOfFileNames(for: .beetlePCEFast, platformSlug: "turbografx-cd")
            == ["syscard3.pce"])
    }

    @Test func plainHuCardsHaveNoBIOSGate() {
        #expect(LibretroBIOSRequirement.atLeastOneOfFileNames(for: .beetlePCEFast, platformSlug: "pce") == nil)
    }
}

@MainActor
struct BIOSSyncUseCaseCDGatingTests {
    private func makeUseCase(
        platforms: [PlatformSchema] = [],
        fileSystem: FakeFileSystem = FakeFileSystem()
    ) -> (BIOSSyncUseCase, FakeAPIClient, FakeFileSystem) {
        let apiClient = FakeAPIClient()
        apiClient.platformsToReturn = platforms
        return (BIOSSyncUseCase(apiClient: apiClient, fileSystem: fileSystem), apiClient, fileSystem)
    }

    @Test func segaCDWithoutAnyRegionBIOSIsMandatoryMissing() async {
        // Mandatory-missing is purely about what's on disk, the server isn't
        // asked; a prior `syncMissing` is what would have fetched it already.
        let (useCase, _, _) = makeUseCase()

        let missing = await useCase.missingMandatory(for: .genesisPlusGX, platformSlug: "segacd")

        #expect(!missing.isEmpty)
    }

    @Test func segaCDWithOneRegionBIOSPresentIsNotMissing() async {
        let fileSystem = FakeFileSystem()
        fileSystem.presentFileNames = ["bios_CD_E.bin"]
        let (useCase, _, _) = makeUseCase(fileSystem: fileSystem)

        let missing = await useCase.missingMandatory(for: .genesisPlusGX, platformSlug: "segacd")

        #expect(missing.isEmpty)
    }

    @Test func plainSegaCartridgePlatformIsNeverMandatoryMissing() async {
        let (useCase, _, _) = makeUseCase()

        let missing = await useCase.missingMandatory(for: .genesisPlusGX, platformSlug: "sms")

        #expect(missing.isEmpty)
    }

    /// PCSX ReARMed has a built-in BIOS, a real one is only an option.
    @Test func playStationStartsWithoutAnyBIOS() async {
        let (useCase, _, _) = makeUseCase()

        let missing = await useCase.missingMandatory(for: .pcsxRearmed, platformSlug: "psx")

        #expect(missing.isEmpty)
    }

    @Test func lynxWithoutItsBootROMIsMandatoryMissing() async {
        let (useCase, _, _) = makeUseCase()

        let missing = await useCase.missingMandatory(for: .handy, platformSlug: "lynx")

        #expect(missing.map(\.fileName) == ["lynxboot.img"])
    }

    @Test func syncMissingDownloadsOnlyWhatsAbsentLocallyAndAvailableOnTheServer() async {
        var platform = makePlatform(id: 1, name: "Sega CD", slug: "segacd")
        platform.firmware = [
            makeFirmware(id: 10, fileName: "bios_CD_U.bin"),
            makeFirmware(id: 11, fileName: "bios_CD_E.bin")
        ]
        let fileSystem = FakeFileSystem()
        fileSystem.presentFileNames = ["bios_CD_U.bin"]
        let (useCase, _, _) = makeUseCase(platforms: [platform], fileSystem: fileSystem)

        await useCase.syncMissing(for: .genesisPlusGX)

        #expect(fileSystem.writtenFileNames == ["bios_CD_E.bin"])
    }
}
