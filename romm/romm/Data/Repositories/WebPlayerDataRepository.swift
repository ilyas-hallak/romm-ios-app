import Foundation
import WebKit

final class WebPlayerDataRepository: PWebPlayerDataRepository {
    /// The web player and EmulatorJS keep saves and states in IndexedDB only.
    private static let saveTypes: Set<String> = [WKWebsiteDataTypeIndexedDBDatabases]

    private let dataStores: () async -> [WKWebsiteDataStore]

    init(dataStores: @escaping () async -> [WKWebsiteDataStore] = WebPlayerDataRepository.allDataStores) {
        self.dataStores = dataStores
    }

    /// One per account, and the one all accounts used before.
    static func allDataStores() async -> [WKWebsiteDataStore] {
        await [.default()] + WKWebsiteDataStore.allDataStoreIdentifiers.map { WKWebsiteDataStore(forIdentifier: $0) }
    }

    func hasData() async -> Bool {
        for store in await dataStores() where await !store.dataRecords(ofTypes: Self.saveTypes).isEmpty {
            return true
        }
        return false
    }

    func deleteAll() async {
        for store in await dataStores() {
            await store.removeData(ofTypes: Self.saveTypes, modifiedSince: .distantPast)
        }
    }
}
