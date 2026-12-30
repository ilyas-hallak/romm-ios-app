import Foundation
import Observation

/// Whether a game can be streamed, and how prominently its page says so.
/// Every screen asks here, so the rule can change in one place.
@MainActor
@Observable
final class TVStreamingOffer {
    enum Placement {
        /// Streaming is the only way to play it on this Apple TV.
        case mainButton
        case moreMenu
    }

    /// The stream covers the whole screen, no other game may start below it.
    @ObservationIgnored var isStreamOpen = false
    /// What the server streams, also while streaming is turned off.
    private(set) var availability = StreamingAvailability.unavailable
    var isEnabled: Bool {
        didSet { preferences.isEnabled = isEnabled }
    }

    @ObservationIgnored private let preferences: PStreamingPreferences
    @ObservationIgnored private let getAvailability: PGetStreamingAvailabilityUseCase

    init(preferences: PStreamingPreferences, getAvailability: PGetStreamingAvailabilityUseCase) {
        self.preferences = preferences
        self.getAvailability = getAvailability
        isEnabled = preferences.isEnabled
    }

    /// Off by default, and pointless on a server that streams nothing. Stays
    /// while it is on, so it can also be turned off without the server.
    var belongsInSettings: Bool { isEnabled || !availability.platformSlugs.isEmpty }

    /// Cheap to call often, the server is only asked once per account.
    func refresh() async {
        let answer = await getAvailability.execute()
        // The screen that asked may be gone, and its account with it.
        guard !Task.isCancelled else { return }
        availability = answer
    }

    /// Call on log out.
    func reset() {
        getAvailability.reset()
        availability = .unavailable
    }

    func streams(platformSlug: String?) -> Bool {
        guard isEnabled, let platformSlug else { return false }
        return availability.platform(platformSlug) != nil
    }

    /// Nil when the page should not mention streaming.
    func placement(platformSlug: String?, playsOnThisAppleTV: Bool) -> Placement? {
        guard streams(platformSlug: platformSlug) else { return nil }
        return playsOnThisAppleTV ? .moreMenu : .mainButton
    }
}
