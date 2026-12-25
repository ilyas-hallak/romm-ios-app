import Testing
import Foundation
@testable import romm

/// The password and tokens belong in the Keychain. Versions before that kept
/// them as plain text in UserDefaults, so their entries have to move over.
@MainActor
struct SetupConfigurationStoreTests {
    private let defaults = UserDefaults(suiteName: "test.\(UUID().uuidString)")!
    private let keychain = FakeKeychainService()

    private var store: SetupConfigurationStore {
        SetupConfigurationStore(userDefaults: defaults, keychain: keychain)
    }

    private var plainText: String {
        defaults.string(forKey: SetupConfigurationStore.configurationKey) ?? ""
    }

    private var containsSecretsInPlainText: Bool {
        ["pa55word", "access-1", "refresh-1"].contains { plainText.contains($0) }
    }

    private func config(password: String? = "pa55word", token: String? = "access-1", refreshToken: String? = "refresh-1") -> SetupConfiguration {
        SetupConfiguration(
            serverURL: "https://romm.example.com",
            username: "player",
            password: password,
            token: token,
            refreshToken: refreshToken,
            setupDate: Date(timeIntervalSinceReferenceDate: 1000),
            version: "5.2.0",
            allowIncompatibleVersionLogin: true,
            alternativeServerURL: "http://192.168.1.2"
        )
    }

    /// Writes the entry the way older versions did, secrets included.
    private func seedLegacyEntry() throws {
        let data = try JSONEncoder().encode(config())
        defaults.set(String(decoding: data, as: UTF8.self), forKey: SetupConfigurationStore.configurationKey)
    }

    @Test func savingKeepsSecretsOutOfUserDefaults() throws {
        try store.save(config())

        #expect(!containsSecretsInPlainText)
        let loaded = try #require(store.load())
        #expect(loaded.password == "pa55word")
        #expect(loaded.token == "access-1")
        #expect(loaded.refreshToken == "refresh-1")
        #expect(loaded.alternativeServerURL == "http://192.168.1.2")
        #expect(loaded.allowIncompatibleVersionLogin)
    }

    @Test func loadingMovesALegacyEntryToTheKeychain() throws {
        try seedLegacyEntry()

        #expect(store.load()?.password == "pa55word")

        #expect(!containsSecretsInPlainText)
        let reloaded = try #require(store.load())
        #expect(reloaded.password == "pa55word")
        #expect(reloaded.token == "access-1")
        #expect(reloaded.refreshToken == "refresh-1")
        #expect(reloaded.serverURL == "https://romm.example.com")
        #expect(reloaded.setupDate == Date(timeIntervalSinceReferenceDate: 1000))
    }

    @Test func aFailedKeychainWriteKeepsTheLegacyEntryAndTheLogin() throws {
        try seedLegacyEntry()
        keychain.saveError = KeychainError.saveFailed(-1)

        #expect(store.load()?.password == "pa55word")
        #expect(plainText.contains("pa55word"))

        keychain.saveError = nil
        #expect(store.load()?.password == "pa55word")
        #expect(!containsSecretsInPlainText)
    }

    @Test func secretsThatCannotBeReadBackKeepTheLegacyEntry() throws {
        try seedLegacyEntry()
        keychain.dropsWrites = true

        #expect(store.load()?.token == "access-1")
        #expect(plainText.contains("access-1"))
    }

    @Test func aFailedSaveLeavesThePreviousLoginAlone() throws {
        try store.save(config())
        keychain.saveError = KeychainError.saveFailed(-1)

        #expect(throws: KeychainError.self) { try store.save(config(password: "other")) }

        #expect(store.load()?.password == "pa55word")
        #expect(!plainText.contains("other"))
    }

    @Test func aConfigurationWithoutSecretsDropsTheStoredOnes() throws {
        try store.save(config())

        try store.save(config(password: nil, token: nil, refreshToken: nil))

        #expect(store.load()?.password == nil)
        #expect(keychain.get(key: SetupConfigurationStore.secretsKey) == nil)
    }

    @Test func clearingRemovesBothParts() throws {
        try store.save(config())

        store.clear()

        #expect(store.load() == nil)
        #expect(keychain.get(key: SetupConfigurationStore.secretsKey) == nil)
        #expect(plainText.isEmpty)
    }

    @Test func clearingSignsOutEvenWhenTheKeychainFails() throws {
        try store.save(config())
        keychain.deleteError = KeychainError.deletionFailed(-1)

        store.clear()

        #expect(store.load() == nil)
    }

    /// The whole path of the Apple TV app: update with a password login in
    /// place, still signed in, then sign out for good.
    @Test func theAppleTVStaysSignedInAfterTheUpdateAndSignsOutCompletely() throws {
        try seedLegacyEntry()
        let store = store
        func launch() -> TVSessionStore {
            TVSessionStore(
                setupRepository: SetupRepository(store: store),
                configurationService: DefaultConfigurationService(store: store),
                clientTokenService: ClientTokenAuthService(keychainService: keychain),
                downloadQueueManager: IdleDownloads()
            )
        }

        #expect(launch().isPaired)
        #expect(!containsSecretsInPlainText)
        #expect(launch().isPaired)

        launch().logOut()

        #expect(!launch().isPaired)
        #expect(keychain.get(key: SetupConfigurationStore.secretsKey) == nil)
    }
}

private struct IdleDownloads: PDownloadCancelling {
    func cancelAll() {}
}
