//
//  SharedSignInRepository.swift
//  romm
//

import Foundation
import Security

/// Backed by its own synchronizable Keychain item (`kSecAttrSynchronizable`),
/// so iCloud Keychain syncs it to the Apple TV app. The existing, device-local
/// login items in `KeychainService` are never touched.
final class SharedSignInRepository: PSharedSignInRepository {
    private let service = "com.romm.app.sharedsignin"
    private let account = "serverURL"
    private let logger = Logger.data

    func saveServerURL(_ url: String) throws {
        guard let data = url.data(using: .utf8) else {
            throw SharedSignInRepositoryError.invalidData
        }

        // Delete first, same as the device-local keychain wrapper: `SecItemAdd`
        // fails if an item for this account/service already exists.
        SecItemDelete(matchQuery() as CFDictionary)

        var addQuery = matchQuery()
        addQuery[kSecValueData as String] = data
        // `...ThisDeviceOnly` accessibility is rejected on a synchronizable item.
        addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock

        let status = SecItemAdd(addQuery as CFDictionary, nil)
        guard status == errSecSuccess else {
            logger.error("Shared sign-in save error: \(status)")
            throw SharedSignInRepositoryError.saveFailed(status)
        }
    }

    func getServerURL() -> String? {
        var query = matchQuery()
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let url = String(data: data, encoding: .utf8) else {
            if status != errSecItemNotFound {
                logger.error("Shared sign-in read error: \(status)")
            }
            return nil
        }
        return url
    }

    func clear() throws {
        let status = SecItemDelete(matchQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            logger.error("Shared sign-in delete error: \(status)")
            throw SharedSignInRepositoryError.deletionFailed(status)
        }
    }

    private func matchQuery() -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: account,
            kSecAttrService as String: service,
            kSecAttrSynchronizable as String: true
        ]
    }
}

enum SharedSignInRepositoryError: LocalizedError {
    case invalidData
    case saveFailed(OSStatus)
    case deletionFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .invalidData:
            return "Invalid server URL"
        case .saveFailed(let status):
            return "Failed to save shared sign-in item: \(status)"
        case .deletionFailed(let status):
            return "Failed to delete shared sign-in item: \(status)"
        }
    }
}
