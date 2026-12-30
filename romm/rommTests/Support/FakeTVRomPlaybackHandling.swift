import Foundation
@testable import romm

@MainActor
final class FakeTVRomPlaybackHandling: TVRomPlaybackHandling {
    var isDownloadedResult = true
    var canPlayResult = true
    var hasCoreResult = true
    /// ROM ids that can't be played, on top of `canPlayResult`.
    var unplayableRomIds: Set<Int> = []
    var makePlaybackResult: Result<TVPlayback, Error> = .failure(FakePlaybackError())
    var stateScopeResult: StateCoreScope?
    /// Runs on every `canPlay`, so a test can move along with the caller's polls.
    var onCanPlay: () -> Void = {}
    private(set) var makePlaybackCallCount = 0
    private(set) var lastResumeSlot: Int?

    func isDownloaded(rom: Rom) -> Bool { isDownloadedResult }
    func canPlay(rom: Rom) -> Bool {
        onCanPlay()
        return canPlayResult && !unplayableRomIds.contains(rom.id)
    }
    func hasCore(rom: Rom) -> Bool { hasCoreResult }
    func playableExtensions(for rom: Rom) -> Set<String>? { nil }
    func stateScope(for rom: Rom) -> StateCoreScope? { stateScopeResult }

    func makePlayback(rom: Rom, resumeSlot: Int?) async throws -> TVPlayback {
        makePlaybackCallCount += 1
        lastResumeSlot = resumeSlot
        return try makePlaybackResult.get()
    }
}

struct FakePlaybackError: Error {}
