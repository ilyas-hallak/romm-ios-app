//
//  SetupConfigurationStore.swift
//  romm
//

import Foundation

/// Persists the setup configuration: the server details in UserDefaults, the
/// password and tokens in the Keychain.
struct SetupConfigurationStore {
    static let configurationKey = "setup_configuration_json"
    static let secretsKey = "setup_secrets"

    fileprivate struct Secrets: Codable, Equatable {
        var password: String?
        var token: String?
        var refreshToken: String?

        var isEmpty: Bool { password == nil && token == nil && refreshToken == nil }
    }

    private let userDefaults: UserDefaults
    private let keychain: PKeychainService
    private let logger = Logger.data

    init(userDefaults: UserDefaults = .standard, keychain: PKeychainService = KeychainService.setupSecrets) {
        self.userDefaults = userDefaults
        self.keychain = keychain
    }

    func load() -> SetupConfiguration? {
        guard let config = storedConfiguration() else { return nil }

        let plainSecrets = Secrets(config)
        guard plainSecrets.isEmpty else {
            moveToKeychain(plainSecrets, of: config)
            return config
        }
        return config.with(storedSecrets())
    }

    /// Writes the Keychain first, so a failure there leaves the stored
    /// configuration as it was.
    func save(_ config: SetupConfiguration) throws {
        let secrets = Secrets(config)
        if secrets.isEmpty {
            try keychain.delete(key: Self.secretsKey)
        } else {
            try saveSecrets(secrets)
        }
        try saveWithoutSecrets(config)
    }

    /// The configuration goes first and signs the user out on its own. Secrets
    /// that could not be deleted are never read without it.
    func clear() {
        userDefaults.removeObject(forKey: Self.configurationKey)
        do {
            try keychain.delete(key: Self.secretsKey)
        } catch {
            logger.error("Failed to delete the stored credentials: \(error)")
        }
    }

    // MARK: - Migration

    /// Older versions kept the secrets in UserDefaults. They only leave it once
    /// the Keychain hands them back, otherwise the next load tries again.
    private func moveToKeychain(_ secrets: Secrets, of config: SetupConfiguration) {
        do {
            try saveSecrets(secrets)
            guard storedSecrets() == secrets else {
                logger.error("Credentials could not be read back from the Keychain, keeping the old entry")
                return
            }
            try saveWithoutSecrets(config)
            logger.info("Moved the credentials to the Keychain")
        } catch {
            logger.error("Failed to move the credentials to the Keychain, keeping the old entry: \(error)")
        }
    }

    // MARK: - Storage

    private func storedConfiguration() -> SetupConfiguration? {
        guard let json = userDefaults.string(forKey: Self.configurationKey), !json.isEmpty else { return nil }
        do {
            return try JSONDecoder().decode(SetupConfiguration.self, from: Data(json.utf8))
        } catch {
            logger.error("Failed to decode the setup configuration: \(error)")
            return nil
        }
    }

    private func saveWithoutSecrets(_ config: SetupConfiguration) throws {
        let data = try JSONEncoder().encode(config.with(Secrets()))
        userDefaults.set(String(decoding: data, as: UTF8.self), forKey: Self.configurationKey)
    }

    private func storedSecrets() -> Secrets {
        guard let json = keychain.get(key: Self.secretsKey),
              let secrets = try? JSONDecoder().decode(Secrets.self, from: Data(json.utf8)) else { return Secrets() }
        return secrets
    }

    private func saveSecrets(_ secrets: Secrets) throws {
        let data = try JSONEncoder().encode(secrets)
        try keychain.save(key: Self.secretsKey, value: String(decoding: data, as: UTF8.self))
    }
}

private extension SetupConfigurationStore.Secrets {
    init(_ config: SetupConfiguration) {
        self.init(password: config.password, token: config.token, refreshToken: config.refreshToken)
    }
}

private extension SetupConfiguration {
    func with(_ secrets: SetupConfigurationStore.Secrets) -> SetupConfiguration {
        SetupConfiguration(
            serverURL: serverURL,
            username: username,
            password: secrets.password,
            token: secrets.token,
            refreshToken: secrets.refreshToken,
            setupDate: setupDate,
            version: version,
            allowIncompatibleVersionLogin: allowIncompatibleVersionLogin,
            alternativeServerURL: alternativeServerURL
        )
    }
}
