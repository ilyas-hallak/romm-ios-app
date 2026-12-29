import Foundation

final class UserDefaultsExternalSaveOwnerStore: PExternalSaveOwnerStore {
    private let keyPrefix = "externalEmulator.saveOwner."
    private let userDefaults: UserDefaults
    private let serverData: PServerDataRepository

    init(userDefaults: UserDefaults = .standard, serverData: PServerDataRepository = ServerDataRepository.shared) {
        self.userDefaults = userDefaults
        self.serverData = serverData
    }

    func isOwn(_ file: ExternalSaveFile, in emulator: ExternalEmulatorID) -> Bool {
        guard let accountId = serverData.currentAccountId else { return true }
        if let owner = owners(for: emulator)[file.fileName] { return owner == accountId }
        // With a single account there is nobody else it could belong to.
        return serverData.knownServers().flatMap(\.accounts).allSatisfy { $0.id == accountId }
    }

    func claim(_ file: ExternalSaveFile, in emulator: ExternalEmulatorID) {
        guard let accountId = serverData.currentAccountId else { return }
        var owners = owners(for: emulator)
        owners[file.fileName] = accountId
        userDefaults.set(owners, forKey: keyPrefix + emulator.rawValue)
    }

    private func owners(for emulator: ExternalEmulatorID) -> [String: String] {
        userDefaults.dictionary(forKey: keyPrefix + emulator.rawValue) as? [String: String] ?? [:]
    }
}
