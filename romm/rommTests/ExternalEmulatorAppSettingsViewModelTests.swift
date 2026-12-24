import Foundation
import Testing
@testable import romm

private final class OneFolderStore: PExternalSaveFolderStore {
    private var folder: URL?

    func remember(folderURL: URL, for emulator: ExternalEmulatorID) throws { folder = folderURL }
    func grantedFolder(for emulator: ExternalEmulatorID) -> ExternalSaveFolderGrant? {
        folder.map { ExternalSaveFolderGrant(url: $0, isStale: false, scoped: false) }
    }
    func forget(_ emulator: ExternalEmulatorID) { folder = nil }
    func grantedEmulators() -> [ExternalEmulatorID] { [] }
}

/// Holds every scan until the test lets it finish.
@MainActor
private final class HeldScans: PScanExternalSavesUseCase {
    private(set) var waiting: [CheckedContinuation<ExternalSaveScan?, Never>] = []

    func execute(for emulator: ExternalEmulatorID) async throws -> ExternalSaveScan? {
        await withCheckedContinuation { waiting.append($0) }
    }

    func executeForAllGranted() async -> [ExternalSaveScan] { [] }

    func waitForScans(_ count: Int) async {
        while waiting.count < count { await Task.yield() }
    }
}

private final class ScanFactory: MockDependencyFactory {
    let scans = HeldScans()
    override func makeScanExternalSavesUseCase() -> PScanExternalSavesUseCase { scans }
}

@MainActor
struct ExternalEmulatorAppSettingsViewModelTests {

    private let factory = ScanFactory()
    private let viewModel: ExternalEmulatorAppSettingsViewModel

    init() {
        factory.externalSaveFolderStore = OneFolderStore()
        viewModel = ExternalEmulatorAppSettingsViewModel(emulator: .manicEmu, factory: factory)
    }

    private func scan(file: String) -> ExternalSaveScan {
        ExternalSaveScan(emulator: .manicEmu, matched: [], unmatchedFileNames: [file], isStale: false)
    }

    /// A big folder picked by mistake is still being read when the right one is picked.
    @Test func aSlowScanDoesNotReplaceTheOneOfANewerFolder() async {
        let first = Task { await viewModel.grantFolder(URL(fileURLWithPath: "/big")) }
        await factory.scans.waitForScans(1)
        let second = Task { await viewModel.grantFolder(URL(fileURLWithPath: "/right")) }
        await factory.scans.waitForScans(2)

        factory.scans.waiting[1].resume(returning: scan(file: "right.sav"))
        await second.value
        factory.scans.waiting[0].resume(returning: scan(file: "big.sav"))
        await first.value

        #expect(viewModel.scan?.unmatchedFileNames == ["right.sav"])
    }

    @Test func aScanDoesNotBringBackADisconnectedFolder() async {
        let granting = Task { await viewModel.grantFolder(URL(fileURLWithPath: "/saves")) }
        await factory.scans.waitForScans(1)

        viewModel.revokeFolder()
        factory.scans.waiting[0].resume(returning: scan(file: "old.sav"))
        await granting.value

        #expect(viewModel.scan == nil)
    }
}
