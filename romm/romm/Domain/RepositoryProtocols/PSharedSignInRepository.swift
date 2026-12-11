//
//  PSharedSignInRepository.swift
//  romm
//

import Foundation

/// Shares the server URL between the iPhone and the Apple TV app through a
/// synchronizable iCloud Keychain item, so the TV can start pairing with it
/// already filled in. Holds only the URL, never credentials or tokens, and
/// is kept separate from the device-local login items.
protocol PSharedSignInRepository {
    func saveServerURL(_ url: String) throws
    func getServerURL() -> String?
    func clear() throws
}
