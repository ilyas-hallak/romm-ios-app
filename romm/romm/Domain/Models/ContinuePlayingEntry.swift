import Foundation

/// A downloaded ROM that was played on this device, with the save state a
/// one-click resume loads.
struct ContinuePlayingEntry: Identifiable, Equatable {
    let rom: DownloadedROM
    let lastPlayedAt: Date
    /// Newest local save state, `nil` when there is none and the game starts
    /// from its battery save alone.
    let resumeSlot: Int?

    var id: Int { rom.id }
}
