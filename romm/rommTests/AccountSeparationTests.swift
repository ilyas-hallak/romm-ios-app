import Foundation
import Testing
@testable import romm

/// Two users of one server on the same device.
@MainActor
struct AccountSeparationTests {
    private let home = "https://home.example"
    private let homeAbroad = "https://home-abroad.example"
    private let mine = Data([1, 2, 3])
    private let other = Data([9, 9, 9])

    // MARK: - Keeping accounts apart

    @Test func savesStatesAndDeviceStayWithTheirAccount() throws {
        let device = try TestDevice()
        device.signIn(to: home, as: 1)
        device.userDefaults.set("device-1", forKey: "sync.deviceId")
        device.serverData.recordDevice(id: "device-1")
        try device.saves.writeBattery(romId: 7, data: mine)
        try device.saves.writeState(romId: 7, slot: 1, data: mine)

        device.signIn(to: home, as: 2)
        #expect(try device.saves.listRomIds().isEmpty)
        #expect(try device.saves.readBattery(romId: 7) == nil)
        #expect(try device.saves.listStates(romId: 7).isEmpty)
        #expect(device.userDefaults.string(forKey: "sync.deviceId") == nil)
        try device.saves.writeBattery(romId: 7, data: other)

        device.signIn(to: home, as: 1)
        #expect(try device.saves.readBattery(romId: 7) == mine)
        #expect(device.userDefaults.string(forKey: "sync.deviceId") == "device-1")
    }

    @Test func bothAccountsPlayTheSameDownload() throws {
        let device = try TestDevice()
        device.signIn(to: home, as: 1)
        try device.addROM(id: 7, name: "Anguna", fileName: "Anguna.gba")

        device.signIn(to: home, as: 2)
        #expect(try device.roms.getAllDownloadedROMs().map(\.id) == [7])
        #expect(device.serverData.canSync(romId: 7))
    }

    @Test func aNewUserNameIsStillTheSameAccount() throws {
        let device = try TestDevice()
        device.signIn(to: home, as: 1)
        try device.saves.writeBattery(romId: 7, data: mine)

        device.serverData.activate(
            .user(id: 1, name: "renamed"), serverId: device.serverData.currentServerId, urls: [home],
            signInAt: Date(), isSettled: true
        )
        #expect(try device.saves.readBattery(romId: 7) == mine)
        #expect(device.serverData.currentAccount?.username == "renamed")
    }

    // MARK: - Saves from before accounts were kept apart

    @Test func onlyTheOwnerGetsTheOldSaves() async throws {
        let device = try TestDevice()
        try device.addLegacyROM(id: 7, name: "Anguna", fileName: "Anguna.gba")
        try device.addLegacySave(romId: 7, mine)
        let anguna = serverRom(id: 7, name: "Anguna", fileName: "Anguna.gba")

        device.signIn(to: home, as: 2, ownsLegacySaves: false)
        await device.match(against: [anguna], includingDetached: true)
        device.serverData.applyRejections()
        // The download is the server's, so it can be played and synced.
        #expect(try device.roms.getAllDownloadedROMs().map(\.id) == [7])
        #expect(try device.saves.readBattery(romId: 7) == nil)
        #expect(device.serverData.canSync(romId: 7))
        #expect(device.serverData.unassignedIds() == [7])
        try device.saves.writeBattery(romId: 7, data: other)

        device.signIn(to: home, as: 1, ownsLegacySaves: true)
        #expect(try device.saves.readBattery(romId: 7) == mine)
        #expect(device.serverData.canSync(romId: 7))

        device.signIn(to: home, as: 2)
        #expect(try device.saves.readBattery(romId: 7) == other)
        #expect(device.serverData.unassignedIds().isEmpty)
    }

    @Test func untilTheQuestionIsAnsweredOldSavesArePlayableButNotSynced() async throws {
        let device = try TestDevice()
        try device.addLegacyROM(id: 7, name: "Anguna", fileName: "Anguna.gba")
        try device.addLegacySave(romId: 7, mine)
        device.serverData.activate(.unnamed, serverId: nil, urls: [home], signInAt: Date(), isSettled: true)

        await device.match(against: [serverRom(id: 7, name: "Anguna", fileName: "Anguna.gba")])

        #expect(try device.saves.readBattery(romId: 7) == mine)
        #expect(!device.serverData.canSync(romId: 7))
    }

    @Test func anOwnerWithNewerSavesKeepsBoth() throws {
        let device = try TestDevice()
        try device.addLegacySave(romId: 7, mine)
        device.signIn(to: home, as: 1, ownsLegacySaves: false)
        try device.saves.writeBattery(romId: 7, data: other)

        #expect(!device.serverData.assign(storedId: 7))
        #expect(try device.saves.readBattery(romId: 7) == other)
    }

    /// Someone else may have used the older version in between.
    @Test func savesAnOlderVersionAddedAreAskedAboutAgain() throws {
        let device = try TestDevice()
        try device.addLegacySave(romId: 7, mine)
        device.signIn(to: home, as: 1, ownsLegacySaves: true)
        let serverId = device.serverData.currentServerId
        let accountId = device.serverData.currentAccountId
        #expect(!device.serverData.needsLegacyAnswer(accountId: accountId, serverId: serverId))

        try device.addLegacySave(romId: 8, other)
        device.relaunch()
        device.serverData.activate(
            .user(id: 1, name: "user1"), serverId: serverId, urls: [home], signInAt: Date(), isSettled: true
        )
        #expect(device.serverData.needsLegacyAnswer(accountId: accountId, serverId: serverId))
        #expect(!device.serverData.canSync(romId: 8))
    }

    // MARK: - Finding out who is signed in

    private func activation(
        _ device: TestDevice, url: String? = nil, user: FakeAuthRepository, signInAt: Date,
        client: DeviceClient? = nil
    ) -> ActivateServerDataUseCase {
        ActivateServerDataUseCase(
            setupRepository: SignedInSetup(url: url ?? home, signInAt: signInAt), authRepository: user,
            apiClient: client ?? DeviceClient(), serverData: device.serverData, downloads: IdleDownloads()
        )
    }

    @Test func anotherUserOnTheSameServerIsASwitch() async throws {
        let device = try TestDevice()
        _ = await activation(device, user: signedInUser(1), signInAt: Date()).execute()
        try device.saves.writeBattery(romId: 7, data: mine)

        let result = await activation(device, user: signedInUser(2), signInAt: Date()).execute()
        #expect(result == .activated(isSwitch: true))
        #expect(try device.saves.readBattery(romId: 7) == nil)
    }

    @Test func aKnownSignInStartsWithoutAConnection() async throws {
        let device = try TestDevice()
        let signInAt = Date()
        _ = await activation(device, user: signedInUser(1), signInAt: signInAt).execute()
        let accountId = device.serverData.currentAccountId

        device.relaunch()
        let result = await activation(device, user: signedInUser(nil), signInAt: signInAt).execute()
        #expect(result == .activated(isSwitch: false))
        #expect(device.serverData.currentAccountId == accountId)
        #expect(device.serverData.canSync(romId: 7))
    }

    @Test func savesOfOneServerFolderAreAskedAbout() async throws {
        for isOwner in [true, false] {
            let device = try TestDevice()
            // Game 8 is older still and had already been matched to this server.
            try device.addLegacySave(romId: 8, mine)
            let serverId = try device.writeIndexWithoutAccounts(url: home, owned: [8])
            let folder = device.savesURL.appendingPathComponent("\(serverId)/7")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try mine.write(to: folder.appendingPathComponent("battery.sav"))

            let useCase = activation(device, user: signedInUser(1), signInAt: Date())
            #expect(await useCase.execute() == .needsAnswer(.ownsSaves(username: "user1")))
            _ = await useCase.answer(.ownsSaves(isOwner))

            #expect(try device.saves.readBattery(romId: 7) == (isOwner ? mine : nil))
            #expect(try device.saves.readBattery(romId: 8) == (isOwner ? mine : nil))
            #expect(device.serverData.canSync(romId: 7))
            #expect(device.serverData.canSync(romId: 8))
            #expect(try Data(contentsOf: folder.appendingPathComponent("battery.sav")) == mine)
        }
    }

    @Test func anUpdateWithoutAConnectionPlaysButDoesNotSync() async throws {
        let device = try TestDevice()
        try device.addLegacySave(romId: 7, mine)
        let signInAt = Date()

        let offline = await activation(device, user: signedInUser(nil), signInAt: signInAt).execute()
        #expect(offline == .activated(isSwitch: false))
        #expect(try device.saves.readBattery(romId: 7) == mine)
        try device.saves.writeBattery(romId: 12, data: other)
        #expect(!device.serverData.canSync(romId: 12))

        // The same sign-in, so what was played in between is this user's.
        device.relaunch()
        let useCase = activation(device, user: signedInUser(1), signInAt: signInAt)
        #expect(await useCase.execute() == .needsAnswer(.ownsSaves(username: "user1")))
        _ = await useCase.answer(.ownsSaves(false))
        #expect(try device.saves.readBattery(romId: 12) == other)
        #expect(device.serverData.canSync(romId: 12))
        #expect(!device.serverData.canSync(romId: -7))
    }

    @Test func anUnreachableServerIsNotTakenForTheLastUser() async throws {
        let device = try TestDevice()
        _ = await activation(device, user: signedInUser(1), signInAt: Date()).execute()
        let firstId = try #require(device.serverData.currentAccountId)
        try device.saves.writeBattery(romId: 7, data: mine)

        let useCase = activation(device, user: signedInUser(nil), signInAt: Date())
        #expect(await useCase.execute() == .needsAnswer(.whichAccount([.init(id: firstId, username: "user1")])))
        _ = await useCase.answer(.account(id: firstId))
        #expect(!device.serverData.canSync(romId: 7))

        // It turns out to be somebody else.
        #expect(!useCase.confirmAccount(user(2)))
        #expect(!device.serverData.canSync(romId: 7))
        #expect(useCase.confirmAccount(user(1)))
        #expect(device.serverData.canSync(romId: 7))
    }

    /// Pairing tokens can lack the right to read the user.
    @Test func aTokenThatMayNotSayWhoItIsStillSyncs() async throws {
        let device = try TestDevice()
        let signInAt = Date()
        let token = signedInUser(error: AuthError.forbidden)
        #expect(await activation(device, user: token, signInAt: signInAt).execute() == .activated(isSwitch: false))
        try device.saves.writeBattery(romId: 7, data: mine)
        #expect(device.serverData.canSync(romId: 7))

        let next = activation(device, user: token, signInAt: Date())
        #expect(await next.execute() == .needsAnswer(.ownsSaves(username: nil)))
        _ = await next.answer(.ownsSaves(false))
        #expect(try device.saves.readBattery(romId: 7) == nil)
    }

    @Test func theSameUserIsFoundAtANewAddress() async throws {
        let device = try TestDevice()
        _ = await activation(device, user: signedInUser(1), signInAt: Date()).execute()
        device.serverData.recordDevice(id: "device-1")
        try device.saves.writeBattery(romId: 7, data: mine)

        let client = DeviceClient(knownDeviceId: "device-1")
        _ = await activation(device, url: homeAbroad, user: signedInUser(1), signInAt: Date(), client: client).execute()
        #expect(try device.saves.readBattery(romId: 7) == mine)
    }

    /// A server answers for a device only to the user it belongs to.
    @Test func aNewAddressIsAskedAboutWhenSomeoneElseSignsIn() async throws {
        let device = try TestDevice()
        _ = await activation(device, user: signedInUser(1), signInAt: Date()).execute()
        let serverId = try #require(device.serverData.currentServerId)
        device.serverData.recordDevice(id: "device-1")

        let client = DeviceClient()
        let useCase = activation(device, url: homeAbroad, user: signedInUser(2), signInAt: Date(), client: client)
        #expect(await useCase.execute() == .needsAnswer(.sameServer(serverId: serverId, previousURL: home)))
        _ = await useCase.answer(.sameServer(true))

        #expect(device.serverData.knownServers().count == 1)
        #expect(device.serverData.currentAccount?.userId == 2)
    }

    // MARK: - Switching while something is running

    @Test func signingOutEndsARunningSync() throws {
        let device = try TestDevice()
        device.signIn(to: home, as: 1)
        try device.saves.writeBattery(romId: 7, data: mine)
        let sync = device.syncAccess()

        // The next sign-in already changes the credentials requests are sent with.
        device.serverData.signOut()
        #expect(!sync.scope.canSync(romId: 7))
        #expect(throws: SyncServerScope.SignInChangedError.self) { try sync.saves.readBattery(romId: 7) }

        device.signIn(to: home, as: 2)
        #expect(!sync.scope.canSync(romId: 7))
        #expect(throws: SyncServerScope.SignInChangedError.self) { try sync.saves.writeBattery(romId: 7, data: mine) }
        #expect(try device.saves.readBattery(romId: 7) == nil)
    }
}
