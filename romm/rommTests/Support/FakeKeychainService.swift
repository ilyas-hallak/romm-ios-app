import Foundation
@testable import romm

/// In-memory stand-in for the real Keychain, so tests that save a client
/// token never touch the actual device Keychain.
final class FakeKeychainService: PKeychainService {
    var saveError: Error?
    var deleteError: Error?
    /// Reports success without storing anything.
    var dropsWrites = false
    private var storage: [String: String] = [:]

    func save(key: String, value: String) throws {
        if let saveError { throw saveError }
        if !dropsWrites { storage[key] = value }
    }

    func get(key: String) -> String? {
        storage[key]
    }

    func delete(key: String) throws {
        if let deleteError { throw deleteError }
        storage.removeValue(forKey: key)
    }
}
