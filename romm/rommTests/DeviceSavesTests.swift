import Foundation
import Testing
@testable import romm

/// Logging out with "delete downloads" takes every save on the device, so the
/// warning has to know about every one of them.
@MainActor
struct DeviceSavesTests {
    private let home = "http://home.example"
    private let friend = "http://friend.example"
    private let mine = Data([1, 2, 3])
    private let newer = Data([1, 2, 4])

    // MARK: - Counting

    @Test func savesOfAnotherServerCountAndAreNamed() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        try device.saves.writeBattery(romId: 7, data: mine)
        device.signIn(to: friend)
        try device.saves.writeBattery(romId: 7, data: mine)

        let summary = try device.localDataSummary()

        #expect(summary.gamesWithUnsyncedSaves == 2)
        #expect(summary.unsyncedGamesOfOthers == 1)
        #expect(summary.hasSavesOfOthers)
    }

    @Test func savesOfAnotherAccountCountAndAreNamed() throws {
        let device = try TestDevice()
        device.signIn(to: home, as: 1)
        try device.saves.writeBattery(romId: 7, data: mine)
        device.signIn(to: home, as: 2)

        let summary = try device.localDataSummary()

        #expect(summary.gamesWithUnsyncedSaves == 1)
        #expect(summary.unsyncedGamesOfOthers == 1)
    }

    @Test func syncedSavesOfAnotherServerAreNamedWithoutAWarning() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        try device.saves.writeBattery(romId: 7, data: mine)
        try device.saves.confirmBattery(romId: 7, contentHash: SaveContentHash.of(mine))
        device.signIn(to: friend)

        let summary = try device.localDataSummary()

        #expect(summary.gamesWithUnsyncedSaves == 0)
        #expect(summary.hasSavesOfOthers)
    }

    @Test func ownSyncedSavesNeedNoWarning() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        let account = try #require(device.serverData.currentAccountId)
        try device.saves.writeBattery(romId: 7, data: mine)
        try device.saves.confirmBattery(romId: 7, contentHash: SaveContentHash.of(mine))
        try device.addFile("LibretroSaves/\(account)-7-Game.srm", mine)

        #expect(try device.localDataSummary() == LocalDataSummary(hasSaves: true))
    }

    /// Deleting has to be offered for these even without a download.
    @Test(arguments: ["Saves/7/battery.sav", "Saves/server_ab_user2/7/states/1.dltastate", "LibretroSaves/Old Game.srm",
                      "Caches/UnzippedROMs/Game/Game.sav", "LibretroSaves/PSP/SAVEDATA/ULUS10041/DATA.BIN"])
    func anySaveIsSomethingToDelete(path: String) throws {
        let device = try TestDevice()
        device.signIn(to: home)
        #expect(try !device.localDataSummary().hasSaves)

        try device.addFile(path, mine)

        #expect(try device.localDataSummary().hasSaves)
    }

    @Test func aGameIsCountedOnceForAllItsFiles() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        let account = try #require(device.serverData.currentAccountId)
        try device.addROM(id: 7, name: "Game", fileName: "Game.gba")
        try device.saves.writeBattery(romId: 7, data: mine)
        try device.addFile("LibretroSaves/\(account)-7-Game.srm", newer, modifiedAt: .distantFuture)
        let folder = "ROMs/" + (try device.roms.occupiedDirectories()[0])
        try device.addFile("\(folder)/Game.sav", newer, modifiedAt: .distantFuture)
        try device.addFile("\(folder)/Game.sav.owner", Data("\(account)-7".utf8))

        #expect(try device.localDataSummary().gamesWithUnsyncedSaves == 1)
    }

    /// What a crash leaves behind: the core has saved, the store has not.
    @Test(arguments: [(Date.distantFuture, 1), (Date.distantPast, 0)])
    func aCoreSaveCountsOnlyWhenItIsAheadOfTheStore(modifiedAt: Date, count: Int) throws {
        let device = try TestDevice()
        device.signIn(to: home)
        try device.addROM(id: 7, name: "Game", fileName: "Game.zip")
        try device.saves.writeBattery(romId: 7, data: mine)
        try device.saves.confirmBattery(romId: 7, contentHash: SaveContentHash.of(mine))
        try device.addFile("Caches/UnzippedROMs/Game/Game.sav", newer, modifiedAt: modifiedAt)

        #expect(try device.localDataSummary().gamesWithUnsyncedSaves == count)
    }

    @Test func aSavePutAsideForAnotherAccountCountsAsTheirs() throws {
        let device = try TestDevice()
        device.signIn(to: home, as: 1)
        let first = try #require(device.serverData.currentAccountId)
        device.signIn(to: home, as: 2)
        try device.addROM(id: 7, name: "Game", fileName: "Game.gba")
        let folder = "ROMs/" + (try device.roms.occupiedDirectories()[0])
        try device.addFile("\(folder)/Game.sav.\(first)-7", mine)
        try device.addFile("\(folder)/Game.rtc.\(first)-7", mine)

        let summary = try device.localDataSummary()

        #expect(summary.gamesWithUnsyncedSaves == 1)
        #expect(summary.unsyncedGamesOfOthers == 1)
    }

    /// Nothing says whose they are or whether they were ever synced.
    @Test func filesOfUnknownOriginCount() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        try device.addFile("LibretroSaves/Old Game.srm", mine)
        try device.addFile("LibretroSaves/Blank.srm", Data(repeating: 0, count: 8))
        try device.addFile("LibretroSaves/PSP/SAVEDATA/ULUS10041DATA00/DATA.BIN", mine)
        try device.addFile("LibretroSaves/PSP/SAVEDATA/ULUS10041DATA01/DATA.BIN", mine)
        try device.addFile("LibretroSaves/PSP/SYSTEM/CACHE/shader.bin", mine)

        let summary = try device.localDataSummary()

        #expect(summary.gamesWithUnsyncedSaves == 2)
        #expect(!summary.hasSavesOfOthers)
    }

    @Test func aSaveWaitingForItsUploadCounts() throws {
        let device = try TestDevice()
        device.signIn(to: home)
        try device.saves.writeBattery(romId: 7, data: mine)
        try device.saves.confirmBattery(romId: 7, contentHash: SaveContentHash.of(mine))
        let account = try #require(device.serverData.currentAccountId)
        try device.addFile("Saves/\(account)/7/external/delta/Game.sav", newer)

        #expect(try device.localDataSummary().gamesWithUnsyncedSaves == 1)
    }

    // MARK: - Deleting

    @Test func deletingLeavesNoSaveOfAnyone() throws {
        let device = try TestDevice()
        try device.addLegacySave(romId: 3, mine)
        device.signIn(to: home)
        try device.saves.writeState(romId: 7, slot: 1, data: mine)
        try device.addROM(id: 7, name: "Game", fileName: "Game.gba")
        let homeFolder = "ROMs/" + (try device.roms.occupiedDirectories()[0])
        for name in ["Game.gba", "Game.sav", "Game.sav.owner", "Game.rtc", "Game.sav.unclaimed", "Game.sav.server_ab_user2-7"] {
            try device.addFile("\(homeFolder)/\(name)", mine)
        }
        try device.addFile("LibretroSaves/Old Game.srm", mine)
        try device.addFile("LibretroSaves/PSP/SAVEDATA/ULUS10041/DATA.BIN", mine)
        try device.addFile("Caches/UnzippedROMs/Game/Game.sav", mine)
        try device.addFile("tmp/Game.sav", mine)
        try device.addFile("tmp/other.txt", mine)
        device.signIn(to: friend)
        try device.addROM(id: 8, name: "Theirs", fileName: "Theirs.gba")
        try device.saves.writeBattery(romId: 8, data: mine)

        try DeleteLocalGameDataUseCase(localROMRepository: device.roms, deviceSaves: device.deviceSaves).execute()

        // The other server's ROM can stay, it is no save and not listed here.
        #expect(try remainingFiles(on: device) == ["\(homeFolder)/.metadata.json", "\(homeFolder)/Game.gba", "tmp/other.txt"])
        #expect(try device.localDataSummary() == LocalDataSummary())
    }

    private func remainingFiles(on device: TestDevice) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: device.root.path)
            .filter { !$0.hasPrefix("Support/") }
            .filter { path in
                var isDirectory: ObjCBool = false
                FileManager.default.fileExists(atPath: device.root.appendingPathComponent(path).path, isDirectory: &isDirectory)
                return !isDirectory.boolValue
            }
            .sorted()
    }
}
