import Foundation

/// One configured emulator app's settings: where its saves are, and whether it
/// stays configured at all.
///
/// Granting a folder is a setup decision made once, so it belongs beside the
/// app it concerns rather than beside a plan that only reads it.
@Observable
@MainActor
final class ExternalEmulatorAppSettingsViewModel {

    let emulator: ExternalEmulatorID

    private(set) var scan: ExternalSaveScan?
    private(set) var hasFolder = false
    private(set) var isInstalled = false
    var errorMessage: String?

    /// Lets a scan that was overtaken by a newer one be told apart.
    private var latestScan = 0
    private let folderStore: PExternalSaveFolderStore
    private let setupStore: PExternalEmulatorSetupStore
    private let scanUseCase: PScanExternalSavesUseCase
    private let playTargetPreference: PPlayTargetPreference
    private let launcher: PExternalAppLauncher

    init(emulator: ExternalEmulatorID, factory: PDependencyFactory = DefaultDependencyFactory.shared) {
        self.emulator = emulator
        self.folderStore = factory.externalSaveFolderStore
        self.setupStore = factory.externalEmulatorSetupStore
        self.scanUseCase = factory.makeScanExternalSavesUseCase()
        self.playTargetPreference = factory.playTargetPreference
        self.launcher = factory.externalAppLauncher
    }

    var displayName: String { emulator.emulator.displayName }

    /// False for an app whose save layout is unknown, which has no folder to
    /// point at and would otherwise offer a picker for nothing.
    var supportsSaveReading: Bool { emulator.emulator.saveLayout != nil }

    var isPlayTarget: Bool { playTargetPreference.current == .external(emulator) }

    func refresh() async {
        updateStatus()
        guard hasFolder else { return }
        latestScan += 1
        let current = latestScan
        let result = try? await scanUseCase.execute(for: emulator)
        // The folder may have been disconnected or replaced while it was read.
        guard hasFolder, current == latestScan else { return }
        scan = result
    }

    private func updateStatus() {
        isInstalled = launcher.isInstalled(emulator.emulator)
        hasFolder = folderStore.grantedFolder(for: emulator) != nil
        if !hasFolder { scan = nil }
    }

    func grantFolder(_ url: URL) async {
        do {
            try folderStore.remember(folderURL: url, for: emulator)
            scan = nil
            await refresh()
        } catch {
            errorMessage = String(
                localized: "Could not keep access to that folder: \(error.localizedDescription)"
            )
        }
    }

    func revokeFolder() {
        folderStore.forget(emulator)
        updateStatus()
    }

    /// Drops the app's setup entirely, folder included. Also clears the Play
    /// target when it pointed here, which would otherwise send the next Play
    /// tap to an app the settings no longer list.
    func removeApp() {
        folderStore.forget(emulator)
        setupStore.forget(emulator)
        if isPlayTarget {
            playTargetPreference.current = .builtIn
        }
        updateStatus()
    }
}
