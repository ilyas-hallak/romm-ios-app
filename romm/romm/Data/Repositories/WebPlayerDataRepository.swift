import Foundation
import WebKit

final class WebPlayerDataRepository: PWebPlayerDataRepository {
    /// The web player and EmulatorJS keep saves and states in IndexedDB only.
    private static let saveTypes: Set<String> = [WKWebsiteDataTypeIndexedDBDatabases]

    private let dataStore: WKWebsiteDataStore

    init(dataStore: WKWebsiteDataStore = .default()) {
        self.dataStore = dataStore
    }

    func hasData() async -> Bool {
        await !dataStore.dataRecords(ofTypes: Self.saveTypes).isEmpty
    }

    func deleteAll() async {
        await dataStore.removeData(ofTypes: Self.saveTypes, modifiedSince: .distantPast)
    }
}
