import Foundation
import Testing
@testable import romm

private final class RecordingScan: PScanExternalSavesUseCase, @unchecked Sendable {
    private(set) var ranOnMainThread: Bool?

    func execute(for emulator: ExternalEmulatorID) throws -> ExternalSaveScan? {
        ranOnMainThread = Thread.isMainThread
        return ExternalSaveScan(emulator: emulator, matched: [], unmatchedFileNames: ["a.sav"], isStale: false)
    }

    func executeForAllGranted() -> [ExternalSaveScan] {
        ExternalEmulatorID.allCases.compactMap { try? execute(for: $0) }
    }
}

@MainActor
struct ExternalSaveFolderScanTests {

    private let scan = RecordingScan()

    /// A big folder read on the main thread got the app killed.
    @Test func aPickedFolderIsReadOffTheMainThread() async {
        let result = await scan.executeInBackground(for: .manicEmu)

        #expect(scan.ranOnMainThread == false)
        #expect(result?.unmatchedFileNames == ["a.sav"])
    }

    @Test func allGrantedFoldersAreReadOffTheMainThread() async {
        let results = await scan.executeForAllGrantedInBackground()

        #expect(scan.ranOnMainThread == false)
        #expect(results.count == ExternalEmulatorID.allCases.count)
    }
}
