import Testing
import Foundation
@testable import romm

struct EmulatorSaveStatesUseCaseTests {

    private func makeUseCase() -> (PEmulatorSaveStatesUseCase, LocalSaveStoreRepository) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("EmulatorSaveStatesUseCaseTests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let store = LocalSaveStoreRepository(rootDirectory: dir)
        return (EmulatorSaveStatesUseCase(saveStore: store), store)
    }

    @Test func noBaselineIsNotForeign() {
        let (useCase, _) = makeUseCase()
        #expect(useCase.isStateFromOtherEmulator(romId: 1, slot: 0) == false)
    }

    @Test func baselineWithoutAKnownFlagIsNotForeign() throws {
        let (useCase, store) = makeUseCase()
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: Date(), contentHash: "x"
        ))
        #expect(useCase.isStateFromOtherEmulator(romId: 1, slot: 0) == false)
    }

    @Test func baselineFlaggedForeignIsForeign() throws {
        let (useCase, store) = makeUseCase()
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: Date(), contentHash: "x", fromOtherEmulator: true
        ))
        #expect(useCase.isStateFromOtherEmulator(romId: 1, slot: 0) == true)
    }

    @Test func baselineFlaggedNotForeignIsNotForeign() throws {
        let (useCase, store) = makeUseCase()
        try store.writeStateBaseline(romId: 1, slot: 0, baseline: StateSyncBaseline(
            serverId: 30, serverUpdatedAt: Date(), contentHash: "x", fromOtherEmulator: false
        ))
        #expect(useCase.isStateFromOtherEmulator(romId: 1, slot: 0) == false)
    }
}
