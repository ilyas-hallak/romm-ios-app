import DeltaCore
import Foundation
import GBADeltaCore
import Testing
@testable import romm

@MainActor
struct NativeEmulatorSessionTests {

    private let session: NativeEmulatorSession
    private let saveStates: PEmulatorSaveStatesUseCase

    init() {
        let factory = MockDependencyFactory()
        saveStates = EmulatorSaveStatesUseCase(saveStore: LocalSaveStoreRepository(
            rootDirectory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        ))
        session = NativeEmulatorSession(
            gameURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).gba"),
            gameType: GBA.core.gameType,
            romId: 1,
            saveStates: saveStates,
            screenPositionPreference: factory.emulatorScreenPositionPreference
        )
    }

    private var mayCoreRun: Bool {
        session.gameViewControllerShouldResumeEmulation(session.viewController)
    }

    /// DeltaCore asks as soon as its view appears. A core that starts before the
    /// save from the server is in place overwrites it with an empty one.
    @Test func theCoreMayNotRunBeforeTheSaveIsInPlace() {
        #expect(!mayCoreRun)
    }

    @Test func returningToTheAppDoesNotStartTheCoreEarly() {
        session.pause()
        session.resume()
        #expect(!mayCoreRun)
    }

    @Test func aSessionThatEndedStaysOff() {
        session.stop()
        session.resume()
        #expect(!mayCoreRun)
    }

    /// The menu already opens while the save is still loading.
    @Test func savingBeforeTheGameRunsKeepsTheStoredState() async throws {
        let stored = Data([1, 2, 3])
        try saveStates.writeState(romId: 1, slot: 0, data: stored)

        await #expect(throws: SaveStateCaptureError.gameNotRunning) {
            try await session.saveState(slot: 0)
        }
        #expect(try saveStates.readState(romId: 1, slot: 0) == stored)
        #expect(!saveStates.hasUndoSave(romId: 1, slot: 0))
    }
}
