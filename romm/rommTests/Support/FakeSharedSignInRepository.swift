import Foundation
@testable import romm

/// In-memory stand-in for the real, synchronizable iCloud Keychain item, so
/// tests never touch the actual device Keychain.
final class FakeSharedSignInRepository: PSharedSignInRepository {
    private(set) var savedServerURL: String?
    private(set) var saveCallCount = 0
    private(set) var clearCallCount = 0
    var clearError: Error?

    func saveServerURL(_ url: String) throws {
        savedServerURL = url
        saveCallCount += 1
    }

    func getServerURL() -> String? {
        savedServerURL
    }

    func clear() throws {
        clearCallCount += 1
        if let clearError { throw clearError }
        savedServerURL = nil
    }
}
