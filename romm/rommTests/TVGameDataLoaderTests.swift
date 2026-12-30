//
//  TVGameDataLoaderTests.swift
//  rommTests
//
//  The Apple TV detail screen's Game Data section: mapping server states and
//  saves onto this device's local slots and battery, without downloading
//  anything until the player actually picks a state to resume from.
//

import Testing
import Foundation
@testable import romm

@MainActor
struct TVGameDataLoaderTests {

    private static let romId = 42

    @Test func stateAlreadyInItsSlotIsMarkedLocal() async throws {
        let store = Self.makeStore()
        try store.writeState(romId: Self.romId, slot: 0, data: Data([0x01]))
        let statesRepository = FakeGameDataStatesRepository()
        statesRepository.states = [Self.makeState(id: 10, fileName: "slot0.state", updatedAt: Date())]
        let loader = Self.makeLoader(store: store, statesRepository: statesRepository)

        let entries = try await loader.loadStates(romId: Self.romId, scope: .deltaCore)

        #expect(entries.count == 1)
        #expect(entries[0].slot == 0)
        #expect(entries[0].isLocal)
        #expect(entries[0].isSelectable)
    }

    @Test func stateWithNoLocalSlotIsNotMarkedLocal() async throws {
        let statesRepository = FakeGameDataStatesRepository()
        statesRepository.states = [Self.makeState(id: 11, fileName: "slot1.state", updatedAt: Date())]
        let loader = Self.makeLoader(store: Self.makeStore(), statesRepository: statesRepository)

        let entries = try await loader.loadStates(romId: Self.romId, scope: .deltaCore)

        #expect(entries.count == 1)
        #expect(entries[0].slot == 1)
        #expect(!entries[0].isLocal)
    }

    @Test func stateFromAnotherEmulatorIsListedButNotSelectable() async throws {
        let statesRepository = FakeGameDataStatesRepository()
        statesRepository.states = [
            Self.makeState(id: 12, fileName: "Chrono Trigger.state", updatedAt: Date(), emulator: "libretro-mednafen_psx")
        ]
        let loader = Self.makeLoader(store: Self.makeStore(), statesRepository: statesRepository)

        let entries = try await loader.loadStates(romId: Self.romId, scope: .deltaCore)

        #expect(entries.count == 1)
        #expect(entries[0].slot == nil)
        #expect(!entries[0].isSelectable)
        #expect(!entries[0].isLocal)
    }

    /// They were made by the server's emulator while streaming.
    @Test func nothingIsSelectableForAPlatformWithoutACore() async throws {
        let statesRepository = FakeGameDataStatesRepository()
        statesRepository.states = [Self.makeState(id: 13, fileName: "slot0.state", updatedAt: Date())]
        let loader = Self.makeLoader(store: Self.makeStore(), statesRepository: statesRepository)

        let entries = try await loader.loadStates(romId: Self.romId, scope: nil)

        #expect(entries.count == 1)
        #expect(entries.first?.isSelectable == false)
    }

    @Test func statesAreSortedNewestFirst() async throws {
        let older = Date(timeIntervalSince1970: 1_000)
        let newer = Date(timeIntervalSince1970: 2_000)
        let statesRepository = FakeGameDataStatesRepository()
        statesRepository.states = [
            Self.makeState(id: 1, fileName: "slot0.state", updatedAt: older),
            Self.makeState(id: 2, fileName: "slot1.state", updatedAt: newer)
        ]
        let loader = Self.makeLoader(store: Self.makeStore(), statesRepository: statesRepository)

        let entries = try await loader.loadStates(romId: Self.romId, scope: .deltaCore)

        #expect(entries.map(\.id) == [2, 1])
    }

    @Test func localStatesOnlyFallsBackToDiskWhenTheServerCannotBeListed() async throws {
        let store = Self.makeStore()
        try store.writeState(romId: Self.romId, slot: 3, data: Data([0x02]))
        let loader = Self.makeLoader(store: store, statesRepository: FakeGameDataStatesRepository())

        let entries = loader.localStatesOnly(romId: Self.romId)

        #expect(entries.count == 1)
        #expect(entries[0].slot == 3)
        #expect(entries[0].isLocal)
    }

    @Test func saveMatchingTheLocalBatteryIsMarkedLocal() async throws {
        let store = Self.makeStore()
        let batteryData = Data([0xAA, 0xBB])
        try store.writeBattery(romId: Self.romId, data: batteryData)
        let savesRepository = FakeGameDataSavesRepository()
        savesRepository.saves = [
            Self.makeSave(id: 1, updatedAt: Date(timeIntervalSince1970: 1_000), contentHash: SaveContentHash.of(batteryData)),
            Self.makeSave(id: 2, updatedAt: Date(timeIntervalSince1970: 2_000), contentHash: "something-else")
        ]
        let loader = Self.makeLoader(store: store, savesRepository: savesRepository)

        let entries = try await loader.loadSaves(romId: Self.romId)

        #expect(entries.count == 2)
        #expect(entries.first { $0.id == 1 }?.isLocal == true)
        #expect(entries.first { $0.id == 2 }?.isLocal == false)
    }

    @Test func resolvingALocalEntryNeverTouchesTheNetwork() async throws {
        let store = Self.makeStore()
        try store.writeState(romId: Self.romId, slot: 0, data: Data([0x01]))
        let statesRepository = FakeGameDataStatesRepository()
        let loader = Self.makeLoader(store: store, statesRepository: statesRepository)
        let entry = TVStateEntry(id: 10, slot: 0, updatedAt: Date(), screenshotURLString: nil, isLocal: true)

        let slot = await loader.resolveSlotForLaunch(romId: Self.romId, entry: entry, scope: .deltaCore)

        #expect(slot == 0)
        #expect(statesRepository.listCallCount == 0)
    }

    @Test func resolvingARemoteOnlyEntryPullsItDownFirst() async throws {
        let store = Self.makeStore()
        let data = Data([0x09, 0x08])
        let statesRepository = FakeGameDataStatesRepository()
        statesRepository.states = [Self.makeState(id: 20, fileName: "slot2.state", updatedAt: Date())]
        statesRepository.dataById[20] = data
        let loader = Self.makeLoader(store: store, statesRepository: statesRepository)
        let entry = TVStateEntry(id: 20, slot: 2, updatedAt: Date(), screenshotURLString: nil, isLocal: false)

        let slot = await loader.resolveSlotForLaunch(romId: Self.romId, entry: entry, scope: .deltaCore)

        #expect(slot == 2)
        #expect(try store.readState(romId: Self.romId, slot: 2) == data)
    }

    @Test func resolvingAnEntryTheServerCanNoLongerDeliverReportsNoSlot() async throws {
        let store = Self.makeStore()
        let statesRepository = FakeGameDataStatesRepository()
        statesRepository.states = [Self.makeState(id: 21, fileName: "slot4.state", updatedAt: Date())]
        // No data registered for id 21, so the download fails.
        let loader = Self.makeLoader(store: store, statesRepository: statesRepository)
        let entry = TVStateEntry(id: 21, slot: 4, updatedAt: Date(), screenshotURLString: nil, isLocal: false)

        let slot = await loader.resolveSlotForLaunch(romId: Self.romId, entry: entry, scope: .deltaCore)

        #expect(slot == nil)
    }

    // MARK: - Helpers

    private static func makeStore() -> LocalSaveStoreRepository {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TVGameDataLoaderTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return LocalSaveStoreRepository(rootDirectory: dir)
    }

    private static func makeLoader(
        store: PSaveStore,
        statesRepository: FakeGameDataStatesRepository = FakeGameDataStatesRepository(),
        savesRepository: FakeGameDataSavesRepository = FakeGameDataSavesRepository()
    ) -> TVGameDataLoader {
        TVGameDataLoader(
            listStatesUseCase: statesRepository,
            listSavesUseCase: savesRepository,
            stateSyncCoordinator: StateSyncCoordinator(
                saveStore: store,
                listStatesUseCase: statesRepository,
                uploadStateUseCase: FakeGameDataUploadStateUseCase(),
                updateStateUseCase: FakeGameDataUpdateStateUseCase(),
                downloadStateUseCase: statesRepository
            ),
            saveStore: store,
            coverURLResolver: CoverURLResolver(serverURL: "https://romm.example.com")
        )
    }

    private static func makeState(
        id: Int, fileName: String, updatedAt: Date, emulator: String? = nil
    ) -> StateSchema {
        StateSchema(
            id: id, romId: romId, userId: 1, fileName: fileName, fileNameNoTags: fileName,
            fileNameNoExt: fileName, fileExtension: "state", filePath: "", fileSizeBytes: 0,
            fullPath: "", downloadPath: "", missingFromFs: false, createdAt: updatedAt,
            updatedAt: updatedAt, emulator: emulator, screenshot: nil
        )
    }

    private static func makeSave(id: Int, updatedAt: Date, contentHash: String) -> SaveSchema {
        SaveSchema(
            id: id, romId: romId, userId: 1, fileName: "sram.srm", fileNameNoTags: "sram",
            fileNameNoExt: "sram", fileExtension: "srm", filePath: "", fileSizeBytes: 0,
            fullPath: "", downloadPath: "", missingFromFs: false, createdAt: updatedAt,
            updatedAt: updatedAt, emulator: nil, screenshot: nil, contentHash: contentHash
        )
    }
}

// MARK: - Test doubles

private final class FakeGameDataStatesRepository: PListServerStatesUseCase, PDownloadStateUseCase, @unchecked Sendable {
    var states: [StateSchema] = []
    var dataById: [Int: Data] = [:]
    private(set) var listCallCount = 0

    func execute(romId: Int) async throws -> [StateSchema] {
        listCallCount += 1
        return states
    }

    func execute(id: Int) async throws -> Data {
        guard let data = dataById[id] else { throw URLError(.fileDoesNotExist) }
        return data
    }
}

private final class FakeGameDataSavesRepository: PListServerSavesUseCase, @unchecked Sendable {
    var saves: [SaveSchema] = []
    func execute(romId: Int) async throws -> [SaveSchema] { saves }
}

private final class FakeGameDataUploadStateUseCase: PUploadStateUseCase, @unchecked Sendable {
    func execute(romId: Int, emulator: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> StateSchema {
        fatalError("not used in these tests")
    }
}

private final class FakeGameDataUpdateStateUseCase: PUpdateStateUseCase, @unchecked Sendable {
    func execute(id: Int, emulator: String?, fileName: String, fileData: Data, screenshotData: Data?) async throws -> StateSchema {
        fatalError("not used in these tests")
    }
}
