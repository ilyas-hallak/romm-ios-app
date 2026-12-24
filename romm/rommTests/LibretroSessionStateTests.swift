import Foundation
import Testing
@testable import romm

private struct NoStemOwners: PFindROMsByFileStemUseCase {
    func execute(stem: String) throws -> Set<Int> { [] }
}

@MainActor
struct LibretroSessionStateTests {

    /// The menu can be opened over the error of a game that failed to load.
    @Test func savingWithoutALoadedGameKeepsTheStoredState() throws {
        let factory = MockDependencyFactory()
        let saveStates = EmulatorSaveStatesUseCase(saveStore: LocalSaveStoreRepository(
            rootDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        ))
        let session = LibretroSession(
            gameURL: URL(fileURLWithPath: "/tmp/Game.cue"),
            core: .pcsxRearmed,
            romId: 1,
            saveStates: saveStates,
            findROMsByFileStem: NoStemOwners(),
            aspectRatioPreference: factory.libretroAspectRatioPreference,
            screenPositionPreference: factory.emulatorScreenPositionPreference
        )
        let stored = Data([1, 2, 3])
        try saveStates.writeState(romId: 1, slot: 0, data: stored)

        #expect(throws: LibretroFrontend.FrontendError.self) { try session.saveState(slot: 0) }
        #expect(try saveStates.readState(romId: 1, slot: 0) == stored)
        #expect(!saveStates.hasUndoSave(romId: 1, slot: 0))
    }
}
