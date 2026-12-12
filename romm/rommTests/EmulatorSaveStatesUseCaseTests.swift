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

    @Test func genesisRefusesAStateFromAnotherEmulator() throws {
        let (useCase, store) = makeUseCase()
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))
        try store.markStateFromOtherEmulator(romId: 1, slot: 0)

        #expect(throws: SaveStateLoadError.foreignEmulator) {
            try useCase.readStateForLoading(romId: 1, slot: 0, gameType: .genesis)
        }
    }

    @Test func genesisLoadsItsOwnState() throws {
        let (useCase, store) = makeUseCase()
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))

        #expect(try useCase.readStateForLoading(romId: 1, slot: 0, gameType: .genesis) == Data([0x01]))
    }

    @Test func otherCoresLoadAStateFromAnotherEmulator() throws {
        let (useCase, store) = makeUseCase()
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))
        try store.markStateFromOtherEmulator(romId: 1, slot: 0)

        #expect(try useCase.readStateForLoading(romId: 1, slot: 0, gameType: .snes) == Data([0x01]))
    }

    @Test func anUnknownGameTypeLoadsAStateFromAnotherEmulator() throws {
        let (useCase, store) = makeUseCase()
        try store.writeState(romId: 1, slot: 0, data: Data([0x01]))
        try store.markStateFromOtherEmulator(romId: 1, slot: 0)

        #expect(try useCase.readStateForLoading(romId: 1, slot: 0, gameType: nil) == Data([0x01]))
    }

    @Test func anEmptySlotReadsAsNil() throws {
        let (useCase, _) = makeUseCase()

        #expect(try useCase.readStateForLoading(romId: 1, slot: 0, gameType: .genesis) == nil)
    }
}
