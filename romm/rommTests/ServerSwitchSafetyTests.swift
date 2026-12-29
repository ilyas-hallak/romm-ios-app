import Foundation
import Testing
@testable import romm

/// Ways a save could end up with the wrong server or out of reach (#227).
@MainActor
struct ServerSwitchSafetyTests {
    private let home = "https://home.example"
    private let homeAbroad = "https://home-abroad.example"
    private let friend = "https://friend.example"
    private let mine = Data([1, 2, 3])
    private let other = Data([9, 9, 9])

    // MARK: - Recognising a server

    /// Older versions kept the device id of the last server that handed one
    /// out, also after signing in somewhere else.
    @Test func aDeviceIdLeftFromAnotherServerDoesNotMergeTheTwo() async throws {
        let device = try TestDevice()
        device.userDefaults.set("home-device", forKey: "sync.deviceId")
        let onFriend = ActivateServerDataUseCase(
            setupRepository: SignedInSetup(url: friend), authRepository: signedInUser(), apiClient: DeviceClient(),
            serverData: device.serverData, downloads: IdleDownloads()
        )
        _ = await onFriend.execute()
        let friendId = device.serverData.currentServerId

        let onHome = ActivateServerDataUseCase(
            setupRepository: SignedInSetup(url: home), authRepository: signedInUser(), apiClient: DeviceClient(knownDeviceId: "home-device"),
            serverData: device.serverData, downloads: IdleDownloads()
        )
        let result = await onHome.execute()

        let wasMergedSilently = result == .activated(isSwitch: false) && device.serverData.currentServerId == friendId
        #expect(!wasMergedSilently)
    }

    /// `nil` stands for a server that gives no clear answer.
    @Test(arguments: [true, false, nil] as [Bool?])
    func aFoundDeviceIdIsKeptOnlyIfTheServerKnowsIt(isKnown: Bool?) async throws {
        let device = try TestDevice()
        device.userDefaults.set("found", forKey: "sync.deviceId")
        let client = DeviceClient(
            knownDeviceId: isKnown == true ? "found" : nil, error: isKnown == nil ? URLError(.timedOut) : nil
        )
        let useCase = ActivateServerDataUseCase(
            setupRepository: SignedInSetup(url: home), authRepository: signedInUser(), apiClient: client,
            serverData: device.serverData, downloads: IdleDownloads()
        )
        _ = await useCase.execute()
        await useCase.confirmDevice()

        let server = try #require(device.serverData.currentAccount)
        #expect(server.deviceId == (isKnown == false ? nil : "found"))
        #expect((server.isDeviceConfirmed == true) == (isKnown == true))
        #expect(device.userDefaults.string(forKey: "sync.deviceId") == server.deviceId)
    }

    /// RomM has renamed platform slugs, "genesis-slash-megadrive" for one.
    @Test(arguments: ["genesis-slash-megadrive", ""])
    func theSameFileUnderARenamedPlatformIsNotAnotherGame(oldSlug: String) async throws {
        let device = try TestDevice()
        try device.addLegacyROM(id: 7, name: "Miniplanets", fileName: "Miniplanets.md", platformSlug: oldSlug)
        try device.addLegacySave(romId: 7, mine)
        device.signIn(to: home)

        await device.match(against: [
            serverRom(id: 7, name: "Miniplanets", fileName: "Miniplanets.md", platformSlug: "genesis")
        ])
        device.relaunch()
        device.signIn(to: home)

        #expect(try device.roms.getAllDownloadedROMs().map(\.id) == [7])
        #expect(try device.saves.readBattery(romId: 7) == mine)
        #expect(!device.serverData.canSync(romId: 7))
    }

    // MARK: - Going back to an older version

    /// The old version writes to the folder without a server again.
    @Test func savesFromAnOlderVersionDoNotHideNewerOnes() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        try device.saves.writeBattery(romId: 7, data: mine)
        try device.addLegacySave(romId: 7, other)

        device.relaunch()
        device.signIn(to: home)

        #expect(try device.saves.readBattery(romId: 7) == mine)
        #expect(try device.saves.readBattery(romId: -7) == other)
        #expect(!device.serverData.canSync(romId: -7))
    }

    /// Downloading a game again must not cut it off from the saves it had.
    @Test func aNewDownloadDoesNotPushOldSavesAside() throws {
        let device = try TestDevice()
        try device.addLegacySave(romId: 7, mine)
        device.signIn(to: home)
        try device.addROM(id: 7, name: "Anguna", fileName: "Anguna.gba")

        device.relaunch()
        device.signIn(to: home)

        #expect(try device.saves.readBattery(romId: 7) == mine)
    }

    // MARK: - Counting saves before a logout (#216)

    /// The same save on two servers: only the one that has it is safe.
    @Test func aSaveIsConfirmedForItsOwnServerOnly() throws {
        let device = try TestDevice()
        for url in [friend, home] {
            device.signIn(to: url)
            try device.saves.writeBattery(romId: 7, data: mine)
        }
        try device.saves.confirmBattery(romId: 7, contentHash: SaveContentHash.of(mine))
        #expect(try unsyncedGames(on: device) == 1)
        #expect(try device.localDataSummary().unsyncedGamesOfOthers == 1)

        device.signIn(to: friend)
        #expect(try unsyncedGames(on: device) == 1)
        #expect(try device.localDataSummary().unsyncedGamesOfOthers == 0)
    }

    /// The set aside copy has no server, whatever is known about the other one.
    @Test func savesSetAsideFromAnOlderVersionCountAsUnsynced() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        try device.saves.writeBattery(romId: 7, data: mine)
        try device.saves.confirmBattery(romId: 7, contentHash: SaveContentHash.of(mine))
        try device.addLegacySave(romId: 7, other)
        device.relaunch()
        device.signIn(to: home)

        #expect(try unsyncedGames(on: device) == 1)
    }

    /// An otherwise empty folder would count as saves of this server and push
    /// older ones aside.
    @Test func confirmingASaveThatIsNotThereLeavesNoTrace() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        try device.saves.confirmBattery(romId: 7, contentHash: "hash")
        try device.addLegacySave(romId: 7, mine)
        device.relaunch()
        device.signIn(to: home)

        #expect(try device.saves.readBattery(romId: 7) == mine)
    }

    private func unsyncedGames(on device: TestDevice) throws -> Int {
        try device.localDataSummary().gamesWithUnsyncedSaves
    }

    // MARK: - An index that cannot be used

    @Test func anIndexThatIsReadableAgainStillKnowsItsServer() throws {
        let device = try deviceThatMovedToANewAddress()
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: device.indexURL.path)
        device.relaunch()
        device.signIn(to: homeAbroad)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: device.indexURL.path)

        #expect(try device.saves.readBattery(romId: 7) == mine)
    }

    @Test func aDamagedIndexStillFindsAServerThatMoved() throws {
        let device = try deviceThatMovedToANewAddress()
        try Data("{".utf8).write(to: device.indexURL)
        device.relaunch()
        device.signIn(to: homeAbroad)

        #expect(try device.saves.readBattery(romId: 7) == mine)
    }

    private func deviceThatMovedToANewAddress() throws -> TestDevice {
        let device = try TestDevice()
        device.signIn(to: home)
        try device.saves.writeBattery(romId: 7, data: mine)
        device.serverData.activate(
            .user(id: 1, name: "user1"), serverId: device.serverData.currentServerId, urls: [homeAbroad],
            signInAt: Date(), isSettled: true
        )
        return device
    }

    // MARK: - Switching while something is still running

    @Test func aDeviceIdThatArrivesLateIsNotKeptForTheNextServer() async throws {
        let device = try TestDevice()
        device.signIn(to: home)
        let repository = device.syncDevices(
            apiClient: LateRegistrationClient { device.signIn(to: friend) }
        )

        _ = await repository.deviceId()

        #expect(device.userDefaults.string(forKey: "sync.deviceId") == nil)
        #expect(device.serverData.knownServers().flatMap(\.accounts).allSatisfy { $0.deviceId == nil })
    }
}

private final class LateRegistrationClient: StubRommAPIClient, @unchecked Sendable {
    private let whileRegistering: @MainActor () -> Void

    init(whileRegistering: @escaping @MainActor () -> Void) { self.whileRegistering = whileRegistering }

    override func registerDevice(_ body: DeviceRegisterRequest) async throws -> DeviceSchema {
        await whileRegistering()
        return DeviceSchema(id: "home-device")
    }
}
