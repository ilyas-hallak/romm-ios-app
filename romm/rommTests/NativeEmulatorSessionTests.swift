import DeltaCore
import Foundation
import GBADeltaCore
import Testing
@testable import romm

@MainActor
struct NativeEmulatorSessionTests {

    private let session: NativeEmulatorSession

    init() {
        let factory = MockDependencyFactory()
        session = NativeEmulatorSession(
            gameURL: FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).gba"),
            gameType: GBA.core.gameType,
            romId: 1,
            saveStates: factory.makeEmulatorSaveStatesUseCase(),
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
}
