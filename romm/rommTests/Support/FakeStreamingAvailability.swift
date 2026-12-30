@testable import romm

@MainActor
final class FakeGetStreamingAvailability: PGetStreamingAvailabilityUseCase {
    var availability: StreamingAvailability

    init(streaming slugs: [String]) {
        availability = StreamingAvailability(platforms: Dictionary(uniqueKeysWithValues: slugs.map {
            ($0, StreamingAvailability.Platform(emulator: $0, supportsMemoryCards: true, supportsLiveStates: false))
        }))
    }

    func execute() async -> StreamingAvailability { availability }
}

extension TVStreamingOffer {
    static func fake(streaming slugs: [String], isEnabled: Bool = true) -> TVStreamingOffer {
        let preferences = FakeStreamingPreferences()
        preferences.isEnabled = isEnabled
        return TVStreamingOffer(preferences: preferences, getAvailability: FakeGetStreamingAvailability(streaming: slugs))
    }
}
