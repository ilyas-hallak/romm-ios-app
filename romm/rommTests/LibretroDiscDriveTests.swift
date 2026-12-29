import Foundation
import Testing
@testable import romm

@MainActor
struct LibretroDiscDriveTests {
    private let core = FakeDiscControl()

    @Test(arguments: [(1, [1: 0, 2: 1, 3: 2]), (2, [1: 1, 2: 0, 3: 2]), (3, [1: 1, 2: 2, 3: 0])])
    func everyDiscHasItsOwnSlotAndTheStartedOneTheFirst(started: Int, slots: [Int: Int]) throws {
        let drive = LibretroDiscDrive(control: core, source: FakeDiscSource(startedNumber: started, available: [1, 2, 3]))
        #expect(drive.currentNumber == started)
        for (number, slot) in slots {
            try drive.change(to: number)
            #expect(core.currentDiscIndex == slot)
            #expect(drive.currentNumber == number)
            #expect(core.insertedFile == (number == started ? "started" : "/disc\(number)"))
        }
    }

    /// The slot is what the core stores in a save state.
    @Test func theSlotOfADiscDoesNotDependOnWhatIsDownloaded() throws {
        let drive = LibretroDiscDrive(control: core, source: FakeDiscSource(startedNumber: 1, available: [1, 3]))
        try drive.change(to: 3)
        #expect(core.currentDiscIndex == 2)
    }

    @Test func theTrayStaysOpenUntilItIsClosed() throws {
        let drive = LibretroDiscDrive(control: core, source: FakeDiscSource(startedNumber: 1, available: [1, 2]))
        try drive.change(to: 2)
        #expect(core.isTrayOpen)
        drive.closeTray()
        #expect(!core.isTrayOpen)
    }

    @Test func anUnreadableDiscLeavesTheOldOneIn() {
        core.unreadableFiles = ["/disc2"]
        let drive = LibretroDiscDrive(control: core, source: FakeDiscSource(startedNumber: 1, available: [1, 2]))
        #expect(throws: LibretroDiscError.changeFailed(number: 2)) { try drive.change(to: 2) }
        #expect(core.insertedFile == "started")
        #expect(!core.isTrayOpen)
    }

    @Test func aStateFromAnotherDiscBringsThatDiscAlong() throws {
        let drive = LibretroDiscDrive(control: core, source: FakeDiscSource(startedNumber: 1, available: [1, 2]))
        core.loadState(fromSlot: 1)
        try drive.insertDiscOfLoadedState()
        #expect(core.insertedFile == "/disc2")
    }

    @Test func aStateWhoseDiscIsNotDownloadedFails() {
        let drive = LibretroDiscDrive(control: core, source: FakeDiscSource(startedNumber: 1, available: [1]))
        core.loadState(fromSlot: 1)
        #expect(throws: LibretroDiscError.missingDisc(number: 2)) { try drive.insertDiscOfLoadedState() }
    }

    /// The iPhone has no disc source, but can get such a state from the TV.
    @Test func aStateFromAnotherDiscFailsWithoutASource() {
        let drive = LibretroDiscDrive(control: core, source: nil)
        #expect(!drive.hasSeveralDiscs)
        core.loadState(fromSlot: 2)
        #expect(throws: LibretroDiscError.missingDisc(number: nil)) { try drive.insertDiscOfLoadedState() }
    }

    @Test func aFileWithAllDiscsKeepsTheCoresOrder() throws {
        core.files = ["/a", "/b", "/c"]
        let drive = LibretroDiscDrive(control: core, source: nil)
        #expect(drive.availableNumbers == [1, 2, 3])
        #expect(core.discCount == 3)
        try drive.change(to: 3)
        #expect(core.insertedFile == "/c")
    }
}

@MainActor
struct DownloadedGameDiscsTests {
    private let repository = RecordingLocalROMRepository()

    @Test(arguments: [
        ("Final Fantasy VII (Europe) (Disc 1).chd", "final fantasy vii (europe)", 1),
        ("Riven (Disc 2 of 5) (Rev 1).cue", "riven (rev 1)", 2),
        ("Panzer_CD02.bin", "panzer", 2),
        ("Game [disk 3].iso", "game", 3),
    ])
    func readsTheDiscFromTheFileName(fileName: String, game: String, number: Int) {
        let disc = GameDisc(fileName: fileName)
        #expect(disc?.game == game)
        #expect(disc?.number == number)
    }

    @Test(arguments: ["Crash Bandicoot (USA).chd", "Discworld (Europe).chd", "Discworld 2.chd", "Game (Track 01).bin"])
    func aSingleDiscGameHasNoNumber(fileName: String) {
        #expect(GameDisc(fileName: fileName) == nil)
    }

    @Test func offersOnlyDownloadedDiscsOfTheSameRelease() throws {
        let started = try rom(1, "Game (USA) (Disc 1).chd")
        repository.downloadedROMs = [
            started,
            try rom(2, "Game (USA) (Disc 2).chd"),
            try rom(3, "Game (USA) (Disc 3).chd", isOnDisk: false),
            try rom(4, "Game (Europe) (Disc 4).chd"),
        ]
        let discs = try #require(DownloadedGameDiscs(
            started: started, localROMRepository: repository,
            resolveROMFile: ResolveROMFileUseCase(resolver: ROMFileResolver(fileSystem: DefaultFileSystemService())),
            allowedExtensions: ["chd"]
        ))
        #expect(discs.startedNumber == 1)
        #expect(discs.availableNumbers() == [1, 2])
        #expect(try discs.fileURL(forDisc: 2).lastPathComponent == "Game (USA) (Disc 2).chd")
        #expect(throws: GetDownloadedROMError.self) { try discs.fileURL(forDisc: 3) }
    }

    private func rom(_ id: Int, _ fileName: String, isOnDisk: Bool = true) throws -> DownloadedROM {
        let directory = "discs-\(UUID())"
        if isOnDisk {
            let url = repository.romsBaseURL.appendingPathComponent(directory)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try Data("disc".utf8).write(to: url.appendingPathComponent(fileName))
        }
        return DownloadedROM(
            id: id, name: "Game", platformName: "PlayStation", platformSlug: "psx", downloadedAt: Date(),
            totalSizeBytes: 0, localDirectory: directory,
            files: [DownloadedROMFile(fileName: fileName, fileSizeBytes: 4)], urlCover: nil
        )
    }
}

@MainActor
private struct FakeDiscSource: PGameDiscSource {
    let startedNumber: Int
    let available: [Int]
    func availableNumbers() -> [Int] { available }
    func fileURL(forDisc number: Int) throws -> URL { URL(fileURLWithPath: "/disc\(number)") }
}

/// Behaves like PCSX ReARMed's own disc control.
@MainActor
private final class FakeDiscControl: PLibretroDiscControl {
    var files: [String?] = ["started"]
    var unreadableFiles: Set<String> = []
    private(set) var currentDiscIndex = 0
    private(set) var isTrayOpen = false

    var discCount: Int { files.count }
    var insertedFile: String? { files.indices.contains(currentDiscIndex) ? files[currentDiscIndex] : nil }

    func loadState(fromSlot slot: Int) { _ = selectDisc(at: slot) }

    func setTrayOpen(_ open: Bool) -> Bool {
        isTrayOpen = open
        return true
    }

    func selectDisc(at index: Int) -> Bool {
        guard index <= files.count else { return false }
        if index < files.count, let file = files[index], unreadableFiles.contains(file) { return false }
        currentDiscIndex = index
        return true
    }

    func setDiscFile(_ path: String, at index: Int) -> Bool {
        files[index] = path
        return index == currentDiscIndex ? selectDisc(at: index) : true
    }

    func addDiscSlot() -> Bool {
        files.append(nil)
        return true
    }
}
