import Foundation
import Testing
@testable import romm

struct GetContinuePlayingUseCaseTests {
    private let roms = RecordingLocalROMRepository()
    private let saveStore = FakeSaveStore()

    private var useCase: GetContinuePlayingUseCase {
        GetContinuePlayingUseCase(localROMRepository: roms, saveStore: saveStore)
    }

    @Test func listsOnlyPlayedRomsMostRecentFirst() throws {
        roms.downloadedROMs = [
            makeDownloadedROM(1, name: "Older", lastPlayedAt: Date(timeIntervalSince1970: 100)),
            makeDownloadedROM(2, name: "Never Played"),
            makeDownloadedROM(3, name: "Newest", lastPlayedAt: Date(timeIntervalSince1970: 300)),
            makeDownloadedROM(4, name: "Middle", lastPlayedAt: Date(timeIntervalSince1970: 200))
        ]

        let entries = try useCase.execute()

        #expect(entries.map(\.id) == [3, 4, 1])
        #expect(entries.first?.lastPlayedAt == Date(timeIntervalSince1970: 300))
    }

    @Test func resumesFromTheMostRecentlyWrittenState() throws {
        roms.downloadedROMs = [makeDownloadedROM(1, name: "Game", lastPlayedAt: Date())]
        saveStore.statesByRomId[1] = [
            SaveStateEntry(slot: 1, modifiedAt: Date(timeIntervalSince1970: 100)),
            SaveStateEntry(slot: 3, modifiedAt: Date(timeIntervalSince1970: 300)),
            SaveStateEntry(slot: 2, modifiedAt: Date(timeIntervalSince1970: 200))
        ]

        #expect(try useCase.execute().first?.resumeSlot == 3)
    }

    @Test func startsFromTheBatterySaveWhenThereIsNoState() throws {
        roms.downloadedROMs = [makeDownloadedROM(1, name: "Game", lastPlayedAt: Date())]

        #expect(try useCase.execute().first?.resumeSlot == nil)
    }
}
