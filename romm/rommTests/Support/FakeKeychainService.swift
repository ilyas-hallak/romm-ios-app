import Foundation
@testable import romm

/// In-memory stand-in for the real Keychain, so tests that save a client
/// token never touch the actual device Keychain.
final class FakeKeychainService: PKeychainService {
    private var storage: [String: String] = [:]

    func save(key: String, value: String) throws {
        storage[key] = value
    }

    func get(key: String) -> String? {
        storage[key]
    }

    func delete(key: String) throws {
        storage.removeValue(forKey: key)
    }
}
