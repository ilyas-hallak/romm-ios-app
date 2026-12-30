import Foundation
import Testing
@testable import romm

struct StreamingPreferencesTests {
    @Test @MainActor func startsOffAndKeepsAFrameRatePerServer() throws {
        let name = "StreamingPreferencesTests.\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        var server = "a"
        let store = UserDefaultsStreamingPreferencesStore(userDefaults: defaults, serverURL: { server })
        #expect(!store.isEnabled && store.quality == .standard)

        store.setFrameRate(.fifty, forRomId: 7)
        #expect(store.frameRate(forRomId: 7) == .fifty)
        server = "b"
        #expect(store.frameRate(forRomId: 7) == nil)
    }
}
