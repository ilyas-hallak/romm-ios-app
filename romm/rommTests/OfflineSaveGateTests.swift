import Foundation
import Testing
@testable import romm

/// What is asked before a game starts on this device.
@MainActor
struct OfflineSaveGateTests {
    private final class Settings: PCloudSaveSyncSettings {
        var isEnabled = true
    }

    private let romId = 7
    private let store = LocalSaveStoreRepository(rootDirectory: FileManager.default.temporaryDirectory
        .appendingPathComponent("OfflineSaveGateTests-\(UUID().uuidString)", isDirectory: true))
    private let settings = Settings()

    private func makeGate(
        _ directions: [SyncPreviewOperation.Direction]?, withoutPlan: SaveSchema? = nil, isReachable: Bool = true
    ) -> OfflineSaveGate {
        let operations = directions?.map {
            SyncPreviewOperation(
                romId: romId, direction: $0, serverFileName: nil, slot: SaveSlot.battery, emulator: nil, reason: nil,
                serverUpdatedAt: nil, saveId: 5
            )
        }
        return OfflineSaveGate(
            saveStore: store, serverData: SingleServerDataScope(), syncSettings: settings,
            previewSync: { _ in
                guard let operations else { throw SyncPreviewError.serverTooOld(version: "4.6.1") }
                return SyncPreview(deviceId: "d1", reportedSaveCount: 1, operations: operations)
            },
            findConflictWithoutPlan: { _ in withoutPlan },
            isServerReachable: { isReachable },
            makeConflict: { [store] in
                BatteryConflictViewModel(
                    romId: $0, saveId: $1, saveStore: store, listSavesUseCase: NoSaves(), resolver: NoResolver(), onResolved: $2
                )
            }
        )
    }

    private var rom: Rom {
        DownloadedROM(
            id: romId, name: "Game", platformName: "GBA", platformSlug: "gba", downloadedAt: Date(), totalSizeBytes: 1,
            localDirectory: "GBA/Game", files: [], urlCover: nil
        ).toRom()
    }
    private var native: LaunchDecision { .native(rom: rom, gameType: .gba) }

    /// Starts the game and answers the conflict dialog, if one comes up.
    private func start(_ gate: OfflineSaveGate, _ decision: LaunchDecision, answer: (OfflineSaveGate) -> Void = { _ in }) async -> (asked: Bool, started: Bool) {
        let start = Task { await gate.mayStart(decision, romId: romId) }
        var asked = false
        for _ in 0..<20 where !asked {
            try? await Task.sleep(for: .milliseconds(10))
            asked = gate.conflict != nil
        }
        if asked {
            answer(gate)
            gate.conflictSheetClosed()
        }
        return (asked, await start.value)
    }

    @Test func aConflictIsAskedAboutBeforeTheGameStarts() async throws {
        let result = await start(makeGate([.conflict]), native)

        #expect(result == (true, false))
        #expect(!store.isBatteryUndecided(romId: romId), "closing the dialog decides nothing and starts nothing")
    }

    /// The mark keeps the save from being synced and makes the conflict visible.
    @Test func decidingLaterStartsTheGameAndKeepsTheConflictOpen() async throws {
        let result = await start(makeGate([.conflict]), native) { $0.decideLater() }

        #expect(result == (true, true))
        #expect(store.isBatteryUndecided(romId: romId))
    }

    @Test(arguments: [SyncPreviewOperation.Direction.upload, .download, .noOp])
    func nothingIsAskedWithoutAConflict(direction: SyncPreviewOperation.Direction) async throws {
        #expect(await start(makeGate([direction]), native) == (false, true))
    }

    /// RomM before 4.9.0 makes no plan, the saves are compared instead.
    @Test func aServerWithoutAPlanIsAskedAboutToo() async throws {
        let save = SaveSchema(
            id: 5, romId: romId, userId: 1, fileName: "a.sav", fileNameNoTags: "a", fileNameNoExt: "a", fileExtension: "sav",
            filePath: "", fileSizeBytes: 1, fullPath: "", downloadPath: "", missingFromFs: false, createdAt: Date(),
            updatedAt: Date(), emulator: nil, screenshot: nil
        )

        #expect(await start(makeGate(nil, withoutPlan: save), native) == (true, false))
        #expect(await start(makeGate(nil), native) == (false, true))
        #expect(await start(makeGate([.upload], withoutPlan: save), native) == (false, true), "a plan has the last word")
    }

    @Test func nothingIsAskedWhenItCouldNotBeSettled() async throws {
        #expect(await start(makeGate([.conflict], isReachable: false), native) == (false, true))
        #expect(await start(makeGate([.conflict]), .web(rom: rom)) == (false, true), "the web player has the server's save")
        settings.isEnabled = false
        #expect(await start(makeGate([.conflict]), native) == (false, true))
    }
}

private struct NoSaves: PListServerSavesUseCase {
    func execute(romId: Int) async throws -> [SaveSchema] { [] }
}

private struct NoResolver: PBatteryConflictResolver {
    func keepServer(romId: Int, saveId: Int, serverUpdatedAt: Date?) async throws {}
    func keepThisDevice(romId: Int, saveId: Int?) async throws {}
}
