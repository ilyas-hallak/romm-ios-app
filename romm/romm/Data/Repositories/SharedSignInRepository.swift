//
//  SharedSignInRepository.swift
//  romm
//

import Foundation

/// Backed by `NSUbiquitousKeyValueStore`, not iCloud Keychain: the Apple TV
/// app never joins iCloud Keychain sync (`kSecAttrSynchronizable` items never
/// reach it), while the key-value store does. It only ever holds a URL, not a
/// secret, so it fits here without needing CloudKit or a document container.
final class SharedSignInRepository: PSharedSignInRepository {
    private let key = "romm.sharedSignIn.serverURL"
    private let store: NSUbiquitousKeyValueStore

    init(store: NSUbiquitousKeyValueStore = .default) {
        self.store = store
        // Picks up a value written on another device before this launch.
        store.synchronize()
    }

    func saveServerURL(_ url: String) throws {
        store.set(url, forKey: key)
        store.synchronize()
    }

    func getServerURL() -> String? {
        store.string(forKey: key)
    }

    func clear() throws {
        store.removeObject(forKey: key)
        store.synchronize()
    }
}
