import Foundation
import Observation

/// Boots a `LibretroSession` for the tvOS player from an already-resolved ROM
/// file. Deliberately independent of the full iOS dependency graph (no
/// `PDependencyFactory`, no networking): saves and states are kept locally by
/// themselves, and only reach the server once the caller hands in a
/// `cloudSync` built from a real API client.
@Observable
@MainActor
final class TVLibretroPlayerViewModel {
    let core: LibretroCore
    var errorMessage: String?
    var session: LibretroSession?
    var isLoading = true
    var onMenuRequested: (() -> Void)?
    var onHotkeyFeedback: ((ControllerHotkeyFeedback) -> Void)?
    var onRewindProgress: ((LibretroRewindController.RewindProgress?) -> Void)?

    private let romFileURL: URL
    let romId: Int
    private let resumeSlot: Int?
    private let cloudSync: CloudSaveSyncService?
    private let controllerProfilePreference: PControllerProfilePreference?
    private let saveStates: PEmulatorSaveStatesUseCase
    private let aspectRatioPreference: PLibretroAspectRatioPreference
    private let screenPositionPreference: PEmulatorScreenPositionPreference
    private let ps1ResolutionPreference: PPS1ResolutionPreference?
    private let picturePreference: PPicturePreference?
    private let rewindPreference: PRewindPreference?
    private let analogSticksPreference: PAnalogSticksPreference?
    private let rumblePreference: PRumblePreference?

    init(
        romFileURL: URL,
        romId: Int,
        core: LibretroCore,
        resumeSlot: Int? = nil,
        cloudSync: CloudSaveSyncService? = nil,
        controllerProfilePreference: PControllerProfilePreference? = nil,
        saveStates: PEmulatorSaveStatesUseCase? = nil,
        aspectRatioPreference: PLibretroAspectRatioPreference? = nil,
        screenPositionPreference: PEmulatorScreenPositionPreference? = nil,
        ps1ResolutionPreference: PPS1ResolutionPreference? = nil,
        picturePreference: PPicturePreference? = nil,
        rewindPreference: PRewindPreference? = nil,
        analogSticksPreference: PAnalogSticksPreference? = nil,
        rumblePreference: PRumblePreference? = nil
    ) {
        self.romFileURL = romFileURL
        self.romId = romId
        self.core = core
        self.resumeSlot = resumeSlot
        self.cloudSync = cloudSync
        self.controllerProfilePreference = controllerProfilePreference
        self.saveStates = saveStates ?? EmulatorSaveStatesUseCase(saveStore: LocalSaveStoreRepository())
        self.aspectRatioPreference = aspectRatioPreference ?? InMemoryLibretroAspectRatioPreference()
        self.screenPositionPreference = screenPositionPreference ?? InMemoryEmulatorScreenPositionPreference()
        self.ps1ResolutionPreference = ps1ResolutionPreference
        self.picturePreference = picturePreference
        self.rewindPreference = rewindPreference
        self.analogSticksPreference = analogSticksPreference
        self.rumblePreference = rumblePreference
    }

    func bootstrap() {
        isLoading = true
        guard FileManager.default.fileExists(atPath: romFileURL.path) else {
            errorMessage = "ROM file not found: \(romFileURL.lastPathComponent)"
            isLoading = false
            return
        }
        let s = LibretroSession(
            gameURL: romFileURL,
            core: core,
            romId: romId,
            saveStates: saveStates,
            findROMsByFileStem: NoOpFindROMsByFileStemUseCase(),
            aspectRatioPreference: aspectRatioPreference,
            screenPositionPreference: screenPositionPreference,
            menuShortcutPreference: FixedL1R1MenuShortcutPreference(),
            faceButtonSwap: controllerProfilePreference,
            rumblePreference: rumblePreference,
            analogSticksPreference: analogSticksPreference,
            ps1ResolutionPreference: ps1ResolutionPreference,
            picturePreference: picturePreference,
            rewindPreference: rewindPreference,
            cloudSync: cloudSync,
            enableControllerHotkeys: true
        )
        s.onMenuRequested = { [weak self] in self?.onMenuRequested?() }
        s.onHotkeyFeedback = { [weak self] feedback in self?.onHotkeyFeedback?(feedback) }
        s.onRewindProgress = { [weak self] progress in self?.onRewindProgress?(progress) }
        session = s
        s.start(resumeSlot: resumeSlot)
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            isLoading = false
        }
    }

    func teardown() {
        session?.stop()
        session = nil
    }
}

/// tvOS never ran DeltaCore or an earlier libretro layout to migrate `.srm`
/// files from, so there is nothing to find by file stem: every tvOS install
/// starts fresh.
private struct NoOpFindROMsByFileStemUseCase: PFindROMsByFileStemUseCase {
    func execute(stem: String) throws -> Set<Int> { [] }
}

/// tvOS always opens the pause menu on L1+R1, not a user choice: a physical
/// controller's B button already doubles as the system Menu press (see
/// `LibretroGameViewController`), so B itself can't also be the shortcut
/// without pausing on every ordinary press.
private final class FixedL1R1MenuShortcutPreference: PEmulatorMenuShortcutPreference {
    var current: EmulatorMenuShortcut {
        get { .l1r1 }
        set {}
    }
}
