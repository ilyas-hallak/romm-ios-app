import Foundation
import Testing
@testable import romm

struct AllOwnExternalSaves: PExternalSaveOwnerStore {
    func isOwn(_ file: ExternalSaveFile, in emulator: ExternalEmulatorID) -> Bool { true }
    func claim(_ file: ExternalSaveFile, in emulator: ExternalEmulatorID) {}
}

struct NoSyncDevice: PSyncDeviceRepository {
    var id: String?
    func syncAPIAvailability() async -> SyncAPIAvailability { .available }
    func snapshotSyncAvailable() async -> Bool { false }
    func deviceId() async -> String? { id }
    func forgetDevice() {}
    func completeSyncSession(sessionId: String, operationsCompleted: Int, operationsFailed: Int) async throws {}
}

/// A server with one save slot per ROM that refuses like RomM does.
private final class FakeSaveServer: PListServerSavesUseCase, PUploadSaveUseCase, @unchecked Sendable {
    struct Upload: Equatable {
        let romId: Int
        let data: Data
        let overwrite: Bool?
    }

    var isDown = false
    var dropsUploads = false
    var refusesWithoutOverwrite = false
    var newest: [Int: Date] = [:]
    var content = Data()
    /// Runs before an upload is judged, like another device getting in first.
    var beforeUpload: (() -> Void)?
    private(set) var uploads: [Upload] = []

    func execute(romId: Int) async throws -> [SaveSchema] {
        if isDown { throw URLError(.timedOut) }
        guard let date = newest[romId] else { return [] }
        var save = schema(romId: romId, updatedAt: date)
        save.contentHash = SaveContentHash.of(content)
        return [save]
    }

    func execute(
        romId: Int, emulator: String?, slot: String?, deviceId: String?, sessionId: String?, autocleanup: Bool?,
        overwrite: Bool?, fileName: String, fileData: Data, screenshotData: Data?
    ) async throws -> SaveSchema {
        beforeUpload?()
        if dropsUploads { throw URLError(.networkConnectionLost) }
        if refusesWithoutOverwrite, overwrite != true { throw APIClientError.conflict("slot moved") }
        uploads.append(Upload(romId: romId, data: fileData, overwrite: overwrite))
        newest[romId] = Date()
        return schema(romId: romId, updatedAt: Date())
    }

    private func schema(romId: Int, updatedAt: Date) -> SaveSchema {
        SaveSchema(
            id: romId, romId: romId, userId: 1, fileName: "a.srm", fileNameNoTags: "a", fileNameNoExt: "a",
            fileExtension: "srm", filePath: "", fileSizeBytes: 1, fullPath: "", downloadPath: "",
            missingFromFs: false, createdAt: updatedAt, updatedAt: updatedAt, emulator: nil, screenshot: nil
        )
    }
}

private final class OneFolder: PExternalSaveFolderStore {
    let url: URL
    init(url: URL) { self.url = url }
    func remember(folderURL: URL, for emulator: ExternalEmulatorID) throws {}
    func grantedFolder(for emulator: ExternalEmulatorID) -> ExternalSaveFolderGrant? {
        ExternalSaveFolderGrant(url: url, isStale: false, scoped: false)
    }
    func forget(_ emulator: ExternalEmulatorID) {}
    func grantedEmulators() -> [ExternalEmulatorID] { [.retroarch] }
}

private final class RunLog: PRecordSaveSyncRunUseCase {
    private(set) var runs: [SaveSyncOutcome] = []
    func execute(_ outcome: SaveSyncOutcome) { runs.append(outcome) }
}

@MainActor
struct ExternalSaveUploaderTests {
    private let home = "https://home.example"
    private let played = Date(timeIntervalSince1970: 1_790_000_000)
    private let device: TestDevice
    private let server = FakeSaveServer()
    private let log = RunLog()

    init() throws {
        device = try TestDevice()
        device.signIn(to: home, as: 1)
    }

    private var owners: UserDefaultsExternalSaveOwnerStore {
        UserDefaultsExternalSaveOwnerStore(userDefaults: device.userDefaults, serverData: device.serverData)
    }

    private var waiting: WaitingExternalSaveRepository {
        WaitingExternalSaveRepository(rootDirectory: device.savesURL, saveStore: device.saves, serverData: device.serverData)
    }

    private func makeUploader() -> ExternalSaveUploader {
        let (scope, saves) = device.syncAccess()
        return ExternalSaveUploader(
            folders: OneFolder(url: device.root), owners: owners,
            waitingSaves: WaitingExternalSaveRepository(rootDirectory: device.savesURL, saveStore: saves, serverData: scope),
            saveStore: saves, listServerSaves: server, uploadSave: server, recordRun: log,
            syncDevice: NoSyncDevice(id: "d1"), serverData: scope, activity: ExternalSaveActivity()
        )
    }

    private func scan(_ data: Data, at date: Date) throws -> [ExternalEmulatorID: ExternalSaveScan] {
        let url = device.root.appendingPathComponent("a.srm")
        try data.write(to: url)
        let candidate = ExternalSaveCandidate(url: url, fileName: "a.srm", sizeBytes: data.count, modifiedAt: date)
        return [.retroarch: ExternalSaveScan(
            emulator: .retroarch, matched: [ExternalSaveFile(candidate: candidate, romId: 7)],
            unmatchedFileNames: [], isStale: false
        )]
    }

    private func upload(_ data: Data, at date: Date) async throws -> [ExternalSaveOutcome] {
        await makeUploader().upload(scans: try scan(data, at: date), deviceId: "d1")[.retroarch] ?? []
    }

    // MARK: - No answer from the server

    @Test func nothingIsSentWithoutKnowingTheServersSaves() async throws {
        server.newest[7] = played.addingTimeInterval(3600)
        server.isDown = true

        #expect(try await upload(Data([1]), at: played) == [.waiting])
        #expect(server.uploads.isEmpty)
        let copy = try #require(waiting.all().first)
        #expect(copy.modifiedAt == played)
        #expect(try waiting.data(of: copy) == Data([1]))
    }

    @Test func withoutAPlanASaveIsKeptAndSentLater() async throws {
        #expect(makeUploader().hold(scans: try scan(Data([1]), at: played))[.retroarch] == [.waiting])
        // Asked again, before the app has written anything new.
        #expect(makeUploader().hold(scans: try scan(Data([1]), at: played))[.retroarch] == [.waiting])
        #expect(waiting.all().map(\.modifiedAt) == [played])
        #expect(server.uploads.isEmpty)

        await makeUploader().retryWaiting()
        #expect(server.uploads == [.init(romId: 7, data: Data([1]), overwrite: false)])
        #expect(waiting.all().isEmpty)
    }

    @Test func withoutAPlanAnotherAccountsSaveIsNotKept() async throws {
        _ = try await upload(Data([1]), at: played)
        device.signIn(to: home, as: 2)
        #expect(makeUploader().hold(scans: try scan(Data([1]), at: played))[.retroarch] == [.notOwn])
        #expect(waiting.all().isEmpty)
    }

    /// Backups are limited per game, repeats would push out the real ones.
    @Test func aCopyTheServerAlreadyHasIsNotBackedUp() async throws {
        server.newest[7] = played
        server.content = Data([1])
        _ = makeUploader().hold(scans: try scan(Data([1]), at: played))

        await makeUploader().retryWaiting()

        #expect(waiting.all().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: backupsFolder.path))
    }

    private var backupsFolder: URL {
        SaveStorePaths.backupsDir(root: device.savesURL, key: device.serverData.key(for: 7))
    }

    @Test func aWaitingSaveIsSentOnceTheServerAnswers() async throws {
        server.isDown = true
        _ = try await upload(Data([1]), at: played)
        // The app goes on writing over its own file.
        try Data([9]).write(to: device.root.appendingPathComponent("a.srm"))

        await makeUploader().retryWaiting()
        #expect(waiting.all().count == 1)
        #expect(log.runs.isEmpty)

        server.isDown = false
        await makeUploader().retryWaiting()
        #expect(server.uploads.map(\.data) == [Data([1])])
        #expect(waiting.all().isEmpty)
        #expect(log.runs.map(\.uploaded) == [1])
    }

    @Test func aWaitingSaveNeverReplacesANewerOne() async throws {
        server.isDown = true
        _ = try await upload(Data([1]), at: played)
        server.isDown = false
        server.newest[7] = played.addingTimeInterval(60)

        await makeUploader().retryWaiting()
        #expect(server.uploads.isEmpty)
        #expect(waiting.all().isEmpty)
        // It may be the only copy left, so it moves to the backups.
        let backups = try FileManager.default.contentsOfDirectory(
            at: SaveStorePaths.backupsDir(root: device.savesURL, key: device.serverData.key(for: 7)),
            includingPropertiesForKeys: nil
        )
        #expect(try backups.map { try Data(contentsOf: $0) } == [Data([1])])
    }

    @Test func aNewerFileTakesThePlaceOfTheWaitingOne() async throws {
        server.isDown = true
        _ = try await upload(Data([1]), at: played)
        _ = try await upload(Data([2]), at: played.addingTimeInterval(60))
        #expect(waiting.all().map(\.modifiedAt) == [played.addingTimeInterval(60)])

        server.isDown = false
        #expect(try await upload(Data([3]), at: played.addingTimeInterval(120)) == [.uploaded])
        #expect(server.uploads.map(\.data) == [Data([3])])
        #expect(waiting.all().isEmpty)
    }

    @Test func anUploadThatDoesNotGetThroughWaitsToo() async throws {
        server.dropsUploads = true
        #expect(try await upload(Data([1]), at: played) == [.waiting])
        #expect(waiting.all().count == 1)
    }

    // MARK: - The server's save changes

    @Test func aSaveThatArrivesDuringTheUploadIsNotReplaced() async throws {
        server.newest[7] = played.addingTimeInterval(-60)
        server.refusesWithoutOverwrite = true
        server.beforeUpload = { [server, played] in server.newest[7] = played.addingTimeInterval(60) }

        #expect(try await upload(Data([1]), at: played) == [.conflict])
        #expect(server.uploads.isEmpty)
    }

    @Test func anOlderSaveOfAnotherDeviceIsReplaced() async throws {
        server.newest[7] = played.addingTimeInterval(-60)
        server.refusesWithoutOverwrite = true

        #expect(try await upload(Data([1]), at: played) == [.uploaded])
        #expect(server.uploads.map(\.overwrite) == [true])
    }

    // MARK: - More than one account

    @Test func aSaveIsNotSentToAnotherAccount() async throws {
        #expect(try await upload(Data([1]), at: played) == [.uploaded])

        device.signIn(to: home, as: 2)
        #expect(try await upload(Data([2]), at: Date().addingTimeInterval(60)) == [.notOwn])
        #expect(server.uploads.count == 1)
    }

    @Test func aSaveNobodyClaimedWaitsForTheUserToSay() async throws {
        device.signIn(to: home, as: 2)
        let scans = try scan(Data([1]), at: played)
        #expect(await makeUploader().upload(scans: scans, deviceId: "d1")[.retroarch] == [.notOwn])

        owners.claim(try #require(scans[.retroarch]?.matched.first), in: .retroarch)
        #expect(await makeUploader().upload(scans: scans, deviceId: "d1")[.retroarch] == [.uploaded])
    }

    @Test func aWaitingSaveStaysWithItsAccount() async throws {
        server.isDown = true
        _ = try await upload(Data([1]), at: played)
        server.isDown = false

        device.signIn(to: home, as: 2)
        #expect(waiting.all().isEmpty)
        await makeUploader().retryWaiting()
        #expect(server.uploads.isEmpty)

        device.signIn(to: home, as: 1)
        await makeUploader().retryWaiting()
        #expect(server.uploads.map(\.data) == [Data([1])])
    }
}
