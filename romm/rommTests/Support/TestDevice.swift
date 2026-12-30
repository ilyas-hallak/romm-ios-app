import Foundation
@testable import romm

/// A temporary documents folder with the real repositories on top, to play
/// through updates, server changes and restarts.
@MainActor
final class TestDevice {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("TestDevice-\(UUID().uuidString)", isDirectory: true)
    let userDefaults = UserDefaults(suiteName: "TestDevice-\(UUID().uuidString)")!
    private(set) var serverData: ServerDataRepository!

    var indexURL: URL { root.appendingPathComponent("Support/server-data.json") }
    var savesURL: URL { root.appendingPathComponent("Saves") }
    var roms: LocalROMRepository {
        LocalROMRepository(romsBaseURL: root.appendingPathComponent("ROMs"), serverData: serverData)
    }
    var saves: LocalSaveStoreRepository {
        LocalSaveStoreRepository(rootDirectory: savesURL, serverData: serverData)
    }

    var deviceSaves: DeviceSavesRepository {
        DeviceSavesRepository(
            localROMRepository: roms, documents: root, caches: root.appendingPathComponent("Caches"),
            temporaryFolder: root.appendingPathComponent("tmp")
        )
    }

    init() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        relaunch()
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func relaunch() {
        serverData = ServerDataRepository(
            fileURL: indexURL, files: ServerDataFiles(documents: root), userDefaults: userDefaults
        )
    }

    /// Signs in and answers the question about older saves.
    func signIn(to url: String, as userId: Int = 1, ownsLegacySaves: Bool = true, isSettled: Bool = true) {
        let serverId = serverData.knownServer(matching: [url])?.id
        let hasAnswered = !serverData.needsLegacyAnswer(accountId: accountId(of: userId, on: serverId), serverId: serverId)
        serverData.activate(
            .user(id: userId, name: "user\(userId)"), serverId: serverId, urls: [url],
            signInAt: Date(), isSettled: isSettled
        )
        if !hasAnswered { serverData.answerLegacyQuestion(isOwner: ownsLegacySaves) }
    }

    private func accountId(of userId: Int, on serverId: String?) -> String? {
        serverData.knownServers().first { $0.id == serverId }?.accounts.first { $0.userId == userId }?.id
    }

    /// What the app would have written with one folder per server.
    func writeIndexWithoutAccounts(url: String, owned: [Int] = []) throws -> String {
        signIn(to: url)
        let serverId = serverData.currentServerId ?? ""
        let entry: [String: Any] = ["owner": serverId, "rejectedBy": []]
        let legacy = Dictionary(uniqueKeysWithValues: owned.map { (String($0), entry) })
        let index: [String: Any] = [
            "servers": [["id": serverId, "urls": [url]]], "currentServerId": serverId,
            "originalServerId": serverId, "legacy": legacy
        ]
        try JSONSerialization.data(withJSONObject: index).write(to: indexURL)
        relaunch()
        return serverId
    }

    /// Writes a save the way versions before the server folders did.
    func addLegacySave(romId: Int, _ data: Data) throws {
        try LocalSaveStoreRepository(rootDirectory: savesURL).writeBattery(romId: romId, data: data)
    }

    func addLegacyROM(id: Int, name: String, fileName: String, platformSlug: String = "gba") throws {
        try LocalROMRepository(romsBaseURL: root.appendingPathComponent("ROMs"))
            .saveDownloadedROM(rom(id: id, name: name, fileName: fileName, platformSlug: platformSlug, serverId: nil))
    }

    func addROM(id: Int, name: String, fileName: String) throws {
        try roms.saveDownloadedROM(rom(id: id, name: name, fileName: fileName, serverId: serverData.currentServerId))
    }

    func match(against serverRoms: [Rom], includingDetached: Bool = false) async {
        await MatchLocalGamesUseCase(
            localROMRepository: roms, romsRepository: ServerRoms(serverRoms), serverData: serverData
        ).execute(includingDetached: includingDetached)
    }

    func localDataSummary() throws -> LocalDataSummary {
        try GetLocalDataSummaryUseCase(localROMRepository: roms, deviceSaves: deviceSaves, serverData: serverData).execute()
    }

    /// Writes a file the way an emulator core does, `path` starts in Documents.
    func addFile(_ path: String, _ data: Data, modifiedAt: Date = Date()) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: url.path)
    }

    /// What a sync that starts now works with.
    func syncAccess() -> (scope: PServerDataScope, saves: LocalSaveStoreRepository) {
        let scope = SyncServerScope(serverData)
        return (scope, LocalSaveStoreRepository(rootDirectory: savesURL, serverData: scope))
    }

    func syncDevices(apiClient: PRommAPIClient) -> SyncDeviceRepository {
        let heartbeat = FakeHeartbeatRepository()
        heartbeat.cachedVersion = "5.0.0"
        return SyncDeviceRepository(
            apiClient: apiClient, userDefaults: userDefaults, heartbeat: heartbeat,
            serverData: serverData
        )
    }

    private func rom(
        id: Int, name: String, fileName: String, platformSlug: String = "gba", serverId: String?
    ) -> DownloadedROM {
        DownloadedROM(
            id: id, name: name, platformName: "gba", platformSlug: platformSlug, downloadedAt: Date(), totalSizeBytes: 1,
            localDirectory: "gba/\(name)\(serverId.map { " \($0)" } ?? "")",
            files: [DownloadedROMFile(fileName: fileName, fileSizeBytes: 1)], urlCover: nil, serverId: serverId
        )
    }
}

func serverRom(id: Int, name: String, fileName: String, platformSlug: String = "gba") -> Rom {
    Rom(id: id, name: name, platformId: 1, urlCover: nil, fileName: fileName, platformSlug: platformSlug)
}

/// A server that answers the lookup by id. Like an old RomM it ignores the
/// filter and returns everything it has.
final class ServerRoms: PRomsRepository {
    private let roms: [Rom]

    init(_ roms: [Rom]) { self.roms = roms }

    func getRoms(byIds romIds: [Int]) async throws -> [Rom] { roms }
    func getRomDetails(id: Int) async throws -> RomDetails { fatalError("not used in these tests") }
    func isRomFavorite(romId: Int) async throws -> Bool { false }
    func toggleRomFavorite(romId: Int, isFavorite: Bool) async throws {}
    func updateLastPlayed(romId: Int) async throws {}
    func searchRoms(query: String) async throws -> [Rom] { [] }
    func searchRomsLegacy(query: String) async throws -> [Rom] { [] }
    func getRecommendations(limit: Int) async throws -> [Recommendation] { [] }

    func getRoms(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, char: String?, orderBy: String?, orderDir: String?, collectionId: Int?) async throws -> PaginatedRomsResponse {
        fatalError("not used in these tests")
    }

    func getRomsWithFilters(platformId: Int?, searchTerm: String?, limit: Int, offset: Int, char: String?, orderBy: String?, orderDir: String?, collectionId: Int?, filters: RomFilters) async throws -> PaginatedRomsResponse {
        fatalError("not used in these tests")
    }
}

/// One game whose server is not known, everything else may sync.
nonisolated struct HeldServerData: PServerDataScope {
    let heldRomId: Int

    var currentServerId: String? { nil }
    func key(for romId: Int) -> ServerDataKey { ServerDataKey(accountId: nil, romId: romId) }
    func canSync(romId: Int) -> Bool { romId != heldRomId }
}
