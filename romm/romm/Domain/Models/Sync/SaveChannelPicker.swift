import Foundation

/// Picks which of a ROM's files save states sync against, mirroring the
/// server's own `sync_file` selection, and which of a ROM's channels is the
/// legacy state-bridge channel RomM files battery/state uploads under.
enum SaveChannelPicker {
    /// The channel label RomM's legacy save-sync bridge files state uploads
    /// under, independent of this app's own channel/branch concept.
    static let stateChannelLabel = "battery"

    /// Disc-image extensions a multi-file format is addressed by, in the
    /// order the server itself prefers them.
    private static let preferredExtensions: Set<String> = ["cue", "gdi", "ccd", "mds", "toc"]

    /// The ROM's own files, same filter the server's `sync_file` applies.
    ///
    /// `RomFileSchema` carries no per-file "missing from disk" flag (only
    /// `DetailedRomSchema` has one, for the whole ROM), so the server's
    /// "not missing from the filesystem" half of the filter is skipped here.
    private static func isGameFile(_ file: RomFileSchema) -> Bool {
        file.category == nil || file.category == .game
    }

    /// The file a ROM's save states sync against: the game files sorted by
    /// name, preferring a disc image (cue/gdi/ccd/mds/toc) when one is
    /// present, else the alphabetically first file.
    static func syncFile(in files: [RomFileSchema]) -> RomFileSchema? {
        let sorted = files.filter(isGameFile).sorted { $0.fileName.lowercased() < $1.fileName.lowercased() }
        return sorted.first { preferredExtensions.contains(($0.fileName as NSString).pathExtension.lowercased()) }
            ?? sorted.first
    }

    /// Every game file id of a ROM, the scope `getSaveChannels` is queried over.
    static func gameFileIds(in files: [RomFileSchema]) -> [Int] {
        files.filter(isGameFile).map(\.id)
    }

    /// The legacy state-bridge channel among a ROM's channels: one this user
    /// owns labelled `stateChannelLabel`, preferring the one already paired
    /// with `syncFileId`.
    static func stateChannel(in channels: [ChannelSchema], syncFileId: Int?) -> ChannelSchema? {
        let candidates = channels.filter {
            $0.isOwn && $0.label.caseInsensitiveCompare(stateChannelLabel) == .orderedSame
        }
        if let syncFileId, let matching = candidates.first(where: { $0.romFileId == syncFileId }) {
            return matching
        }
        return candidates.first
    }
}
