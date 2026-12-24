import Foundation

enum SaveKind: Equatable {
    case battery
    case state(slot: Int)
}

struct SaveStateEntry: Equatable, Identifiable {
    let slot: Int
    let modifiedAt: Date
    var id: Int { slot }
}

enum SaveStateCaptureError: LocalizedError {
    /// The core never finished writing the state file it was asked for.
    case incomplete
    /// The core has no game yet, so there is nothing to capture or load into.
    case gameNotRunning

    var errorDescription: String? {
        switch self {
        case .incomplete:
            return "The emulator did not finish writing the save state. Nothing was overwritten."
        case .gameNotRunning:
            return "The game has not started yet. Nothing was changed."
        }
    }
}

enum SaveStateLoadError: LocalizedError {
    /// This core's save-state parser isn't safe with a layout another
    /// emulator wrote (see `DeltaGameType.loadsStatesFromOtherEmulators`).
    case foreignEmulator

    var errorDescription: String? {
        switch self {
        case .foreignEmulator:
            return "This save state was made by another emulator and can't be loaded here."
        }
    }
}
