@testable import romm

@MainActor
final class FakeGetStreamingAvailability: PGetStreamingAvailabilityUseCase {
    var availability: StreamingAvailability

    init(streaming slugs: [String]) {
        availability = StreamingAvailability(platforms: Dictionary(uniqueKeysWithValues: slugs.map {
            ($0, StreamingAvailability.Platform(emulator: $0, supportsMemoryCards: true, supportsLiveStates: false))
        }))
    }

    /// Runs before the answer, to look at a screen that is still waiting.
    var beforeAnswer: () -> Void = {}

    func execute() async -> StreamingAvailability {
        beforeAnswer()
        return availability
    }

    func reset() {}
}

extension TVStreamingOffer {
    static func fake(streaming slugs: [String], isEnabled: Bool = true) -> TVStreamingOffer {
        let preferences = FakeStreamingPreferences()
        preferences.isEnabled = isEnabled
        return TVStreamingOffer(preferences: preferences, getAvailability: FakeGetStreamingAvailability(streaming: slugs))
    }
}
