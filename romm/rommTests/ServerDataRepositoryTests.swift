import Foundation
import Testing
@testable import romm

/// Saves and downloads of two servers that use the same ROM ids (#227).
@MainActor
struct ServerDataRepositoryTests {
    private let home = "https://home.example"
    private let friend = "https://friend.example"
    private let anguna = Data([1, 2, 3])
    private let other = Data([9, 9, 9])

    // MARK: - Keeping servers apart

    @Test func aSecondServerNeverSeesTheSavesOfTheFirst() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        try device.saves.writeBattery(romId: 7, data: anguna)

        device.signIn(to: friend)
        #expect(try device.saves.listRomIds().isEmpty)
        #expect(try device.saves.readBattery(romId: 7) == nil)
        try device.saves.writeBattery(romId: 7, data: other)

        device.signIn(to: home)
        #expect(try device.saves.listRomIds() == [7])
        #expect(try device.saves.readBattery(romId: 7) == anguna)
    }

    @Test func downloadsAreOnlyListedOnTheirServer() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        try device.addROM(id: 7, name: "Anguna", fileName: "Anguna.gba")

        device.signIn(to: friend)
        #expect(try device.roms.getAllDownloadedROMs().isEmpty)
        #expect(try device.roms.occupiedDirectories().count == 1)

        device.signIn(to: home)
        #expect(try device.roms.getDownloadedROM(byId: 7)?.name == "Anguna")
    }

    @Test func coreSavesAreFoundNextToTheROM() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        try device.addROM(id: 7, name: "Anguna", fileName: "Anguna.gba")
        let rom = try #require(try device.roms.getDownloadedROM(byId: 7))
        #expect(try device.roms.coreSaves(of: rom).isEmpty)

        let folder = device.roms.romsBaseURL.appendingPathComponent(rom.localDirectory)
        try anguna.write(to: folder.appendingPathComponent("Anguna.sav"))

        #expect(try device.roms.coreSaves(of: rom).map(\.data) == [anguna])
    }

    @Test func theSameGameFromTwoServersGetsTwoFolders() async throws {
        let device = try TestDevice()
        let rom = serverRom(id: 7, name: "Anguna", fileName: "Anguna.gba")
        func download() async throws -> String {
            let finalizer = ROMDownloadFinalizer(
                repository: device.roms, storageProbe: UnlimitedStorage(), serverData: device.serverData
            )
            let destination = try await finalizer.prepare(rom: rom, files: [], reservedBytes: 0)
            // A restart prepares the same download again and has to find its folder.
            let again = try await finalizer.prepare(rom: rom, files: [], reservedBytes: 0)
            #expect(again.relativePath == destination.relativePath)
            return try finalizer.writeMetadata(rom: rom, destination: destination, validatedFiles: []).localDirectory
        }

        var folders: Set<String> = []
        for server in [home, friend, "https://third.example"] {
            device.signIn(to: server)
            folders.insert(try await download())
        }
        #expect(folders.count == 3)
    }

    @Test func handoffsAndDeviceIdStayWithTheirServer() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        device.userDefaults.set("home-device", forKey: "sync.deviceId")
        device.serverData.recordDevice(id: "home-device")
        let handoffs = UserDefaultsExternalEmulatorHandoffStore(
            userDefaults: device.userDefaults, serverData: device.serverData
        )
        handoffs.markHandedOff(romId: 7, to: .retroarch)

        device.signIn(to: friend)
        #expect(device.userDefaults.string(forKey: "sync.deviceId") == nil)
        #expect(!handoffs.hasHandedOff(romId: 7, to: .retroarch))

        device.signIn(to: home)
        #expect(device.userDefaults.string(forKey: "sync.deviceId") == "home-device")
        #expect(handoffs.hasHandedOff(romId: 7, to: .retroarch))
    }

    @Test func aDeviceIdFromTheBrowserSignInBelongsToTheNewServer() throws {
        let device = try TestDevice()
        device.userDefaults.set("home-device", forKey: "sync.deviceId")
        device.signIn(to: home)

        device.userDefaults.set("friend-device", forKey: "sync.deviceId")
        device.signIn(to: friend)
        #expect(device.userDefaults.string(forKey: "sync.deviceId") == "friend-device")

        device.signIn(to: home)
        #expect(device.userDefaults.string(forKey: "sync.deviceId") == "home-device")
    }

    /// Downloads finish in the background before the app gets to sign in.
    @Test func afterARelaunchDataStillGoesToTheLastServer() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        try device.saves.writeBattery(romId: 7, data: anguna)

        device.relaunch()
        try device.addROM(id: 7, name: "Anguna", fileName: "Anguna.gba")
        #expect(try device.saves.readBattery(romId: 7) == anguna)

        device.signIn(to: home)
        #expect(device.serverData.unassignedIds().isEmpty)
        #expect(try device.saves.readBattery(romId: 7) == anguna)
    }

    // MARK: - Data from before the update

    @Test func oldSavesStayInPlaceAndWaitForAMatch() async throws {
        let device = try TestDevice()
        try device.addLegacyROM(id: 7, name: "Anguna", fileName: "Anguna.gba")
        try device.addLegacySave(romId: 7, anguna)

        device.signIn(to: home)
        #expect(try device.saves.readBattery(romId: 7) == anguna)
        #expect(!device.serverData.canSync(romId: 7))

        await device.match(against: [serverRom(id: 7, name: "Anguna", fileName: "Anguna.gba")])
        #expect(device.serverData.canSync(romId: 7))
        #expect(try Data(contentsOf: device.savesURL.appendingPathComponent("7/battery.sav")) == anguna)

        device.signIn(to: friend)
        #expect(try device.saves.listRomIds().isEmpty)
        #expect(try device.roms.getAllDownloadedROMs().isEmpty)
    }

    @Test func aDifferentGameUnderTheSameIdIsNeverSyncedAndStaysPlayable() async throws {
        let device = try TestDevice()
        try device.addLegacyROM(id: 7, name: "Anguna", fileName: "Anguna.gba")
        try device.addLegacySave(romId: 7, anguna)
        device.signIn(to: friend)

        await device.match(against: [serverRom(id: 7, name: "Another World", fileName: "Another_world.gba")])
        // Nothing changes its id while the app is running.
        #expect(try device.roms.getAllDownloadedROMs().map(\.id) == [7])
        #expect(!device.serverData.canSync(romId: 7))

        device.relaunch()
        device.signIn(to: friend)
        let detached = try #require(try device.roms.getAllDownloadedROMs().first)
        #expect(detached.id == -7)
        #expect(try device.saves.readBattery(romId: -7) == anguna)
        #expect(!device.serverData.canSync(romId: -7))

        // The server's own game 7 starts with an empty slate and may sync.
        #expect(try device.saves.readBattery(romId: 7) == nil)
        #expect(device.serverData.canSync(romId: 7))
        try device.saves.writeBattery(romId: 7, data: other)
        #expect(try device.saves.readBattery(romId: -7) == anguna)
    }

    @Test func playingADetachedGameKeepsItsStoredId() throws {
        let device = try TestDevice()
        try device.addLegacyROM(id: 7, name: "Anguna", fileName: "Anguna.gba")
        device.signIn(to: home)
        device.signIn(to: friend)

        try device.roms.recordPlayed(romId: -7)

        device.signIn(to: home)
        #expect(try device.roms.getDownloadedROM(byId: 7)?.lastPlayedAt != nil)
    }

    @Test(arguments: [
        serverRom(id: 7, name: "Anguna", fileName: "Anguna v2.gba"),
        serverRom(id: 8, name: "Anguna", fileName: "Anguna.gba")
    ])
    func anUnclearMatchIsLeftToTheUser(onServer rom: Rom) async throws {
        let device = try TestDevice()
        try device.addLegacyROM(id: 7, name: "Anguna", fileName: "Anguna.gba")
        device.signIn(to: home)

        await device.match(against: [rom])
        device.relaunch()
        device.signIn(to: home)

        #expect(device.serverData.unassignedIds() == [7])
        #expect(!device.serverData.canSync(romId: 7))
        #expect(device.serverData.assign(storedId: 7))
        #expect(device.serverData.canSync(romId: 7))
    }

    /// A fresh download says nothing about where older saves come from.
    @Test func savesWithoutTheirOldDownloadAreNotMatchedByANewOne() async throws {
        let device = try TestDevice()
        try device.addLegacySave(romId: 7, anguna)
        device.signIn(to: home)
        try device.addROM(id: 7, name: "Another World", fileName: "Another_world.gba")

        await device.match(against: [serverRom(id: 7, name: "Another World", fileName: "Another_world.gba")])

        #expect(!device.serverData.canSync(romId: 7))
        #expect(device.serverData.unassignedIds() == [7])
    }

    @Test func assigningNeverHidesSavesTheServerAlreadyHas() throws {
        let device = try TestDevice()
        try device.addLegacySave(romId: 7, anguna)
        device.signIn(to: home)
        device.signIn(to: friend)
        try device.saves.writeBattery(romId: 7, data: other)

        #expect(!device.serverData.assign(storedId: 7))
        #expect(try device.saves.readBattery(romId: 7) == other)
        #expect(try device.saves.readBattery(romId: -7) == anguna)
    }

    @Test func aGameOwnedByOneServerCannotBeTakenByAnother() throws {
        let device = try TestDevice()
        try device.addLegacySave(romId: 7, anguna)
        device.signIn(to: home)
        device.serverData.assign(storedId: 7)
        device.signIn(to: friend)

        #expect(device.serverData.unassignedIds().isEmpty)
        #expect(!device.serverData.assign(storedId: 7))
    }

    // MARK: - Interruptions

    /// Whatever step of the switch the app dies in, the files are untouched
    /// and the next launch starts over.
    @Test func aSwitchThatCannotBeSavedLosesNothing() throws {
        let device = try TestDevice()
        try device.addLegacyROM(id: 7, name: "Anguna", fileName: "Anguna.gba")
        try device.addLegacySave(romId: 7, anguna)
        // A file where the index folder belongs, so every write fails.
        let blocker = device.indexURL.deletingLastPathComponent()
        try Data().write(to: blocker)

        device.signIn(to: home)
        try device.saves.writeBattery(romId: 12, data: other)
        #expect(!FileManager.default.fileExists(atPath: device.indexURL.path))

        try FileManager.default.removeItem(at: blocker)
        device.relaunch()
        device.signIn(to: home)
        #expect(try device.saves.readBattery(romId: 7) == anguna)
        #expect(try device.saves.readBattery(romId: 12) == other)
        #expect(!device.serverData.canSync(romId: 7))
        #expect(try device.roms.getAllDownloadedROMs().map(\.id) == [7])
    }

    @Test func aDamagedIndexIsSetAsideAndServerFoldersAreFoundAgain() throws {
        let device = try TestDevice()
        try device.addLegacySave(romId: 7, anguna)
        device.signIn(to: home)
        try device.saves.writeBattery(romId: 12, data: other)
        let half = try Data(contentsOf: device.indexURL).prefix(20)
        try half.write(to: device.indexURL)

        device.relaunch()
        device.signIn(to: home)

        #expect(try device.saves.listRomIds() == [7, 12])
        #expect(try device.saves.readBattery(romId: 12) == other)
        #expect(!device.serverData.canSync(romId: 7))
        #expect(try Data(contentsOf: device.indexURL.appendingPathExtension("damaged")) == half)
    }

    @Test func anIndexThatCannotBeReadYetIsNotOverwritten() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        let stored = try Data(contentsOf: device.indexURL)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: device.indexURL.path)

        device.relaunch()
        device.signIn(to: friend)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: device.indexURL.path)

        #expect(try Data(contentsOf: device.indexURL) == stored)
    }

    @Test func entriesGoAwayWithTheirData() throws {
        let device = try TestDevice()
        try device.addLegacySave(romId: 7, anguna)
        device.signIn(to: home)
        try device.saves.deleteSaves(romId: 7)

        device.relaunch()
        device.signIn(to: home)
        #expect(device.serverData.unassignedIds().isEmpty)
        #expect(device.serverData.canSync(romId: 7))
    }
}

private struct UnlimitedStorage: PDeviceStorageProbe {
    func checkStorage(forAdditionalBytes bytes: Int64) async -> (fits: Bool, availableBytes: Int64) { (true, .max) }
}
