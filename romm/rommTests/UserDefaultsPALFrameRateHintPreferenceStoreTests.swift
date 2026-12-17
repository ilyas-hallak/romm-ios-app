import Testing
import Foundation
@testable import romm

struct UserDefaultsPALFrameRateHintPreferenceStoreTests {

    private func makeStore() -> (UserDefaultsPALFrameRateHintPreferenceStore, UserDefaults, String) {
        let suiteName = "PALFrameRateHintPreferenceStoreTests-\(UUID().uuidString)"
        let userDefaults = UserDefaults(suiteName: suiteName)!
        return (UserDefaultsPALFrameRateHintPreferenceStore(userDefaults: userDefaults), userDefaults, suiteName)
    }

    @Test func defaultsToNotDismissed() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        #expect(store.hasDismissedHint == false)
    }

    @Test func setThenGetRoundTrips() {
        let (store, userDefaults, suiteName) = makeStore()
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        store.hasDismissedHint = true

        #expect(store.hasDismissedHint == true)
    }
}
