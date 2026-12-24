import Testing
import Foundation
@testable import romm

@MainActor
struct TVSessionStoreTests {

    private func makeStore(
        setupRepository: FakeTVSetupRepository,
        clientTokenService: ClientTokenAuthService = ClientTokenAuthService(keychainService: FakeKeychainService())
    ) -> TVSessionStore {
        TVSessionStore(
            setupRepository: setupRepository,
            configurationService: FakeTVConfigurationService(repository: setupRepository),
            clientTokenService: clientTokenService,
            downloadQueueManager: NoOpDownloadCancelling()
        )
    }

    @Test func noConfigurationIsNotPaired() {
        let store = makeStore(setupRepository: FakeTVSetupRepository(configuration: nil))
        #expect(!store.isPaired)
    }

    @Test func clientTokenAuthWithATokenInKeychainIsPaired() {
        let keychain = FakeKeychainService()
        let clientTokenService = ClientTokenAuthService(keychainService: keychain)
        try? clientTokenService.saveToken("rmm_abc", info: ClientTokenInfo(tokenId: 0, name: "Apple TV", scopes: [], expiresAt: nil))
        let repository = FakeTVSetupRepository(configuration: .stub, authMethod: .clientToken)

        let store = makeStore(setupRepository: repository, clientTokenService: clientTokenService)

        #expect(store.isPaired)
    }

    @Test func clientTokenAuthWithoutATokenIsNotPaired() {
        let repository = FakeTVSetupRepository(configuration: .stub, authMethod: .clientToken)

        let store = makeStore(setupRepository: repository)

        #expect(!store.isPaired)
    }

    @Test func classicAuthWithATokenOnTheConfigurationIsPaired() {
        let repository = FakeTVSetupRepository(configuration: .stub(token: "oauth-token"), authMethod: .classic)

        let store = makeStore(setupRepository: repository)

        #expect(store.isPaired)
    }

    @Test func classicAuthWithoutATokenIsNotPaired() {
        let repository = FakeTVSetupRepository(configuration: .stub(token: nil), authMethod: .classic)

        let store = makeStore(setupRepository: repository)

        #expect(!store.isPaired)
    }

    @Test func logOutClearsTheConfigurationAndCancelsDownloads() {
        let repository = FakeTVSetupRepository(configuration: .stub(token: "oauth-token"), authMethod: .classic)
        let downloads = NoOpDownloadCancelling()
        let store = TVSessionStore(
            setupRepository: repository,
            configurationService: FakeTVConfigurationService(repository: repository),
            clientTokenService: ClientTokenAuthService(keychainService: FakeKeychainService()),
            downloadQueueManager: downloads
        )
        #expect(store.isPaired)

        store.logOut()

        #expect(!store.isPaired)
        #expect(repository.clearCallCount == 1)
        #expect(downloads.cancelAllCallCount == 1)
    }

    /// The password login lives in the stored configuration, so a leftover
    /// would log the next launch right back in.
    @Test func loggingOutOfAPasswordLoginSurvivesTheNextLaunch() {
        let repository = FakeTVSetupRepository(configuration: .stub(token: "oauth-token"), authMethod: .classic)

        makeStore(setupRepository: repository).logOut()

        #expect(!makeStore(setupRepository: repository).isPaired)
    }
}

private final class FakeTVSetupRepository: PSetupRepository {
    var configuration: SetupConfiguration?
    private var authMethod: AuthMethod
    private(set) var clearCallCount = 0

    init(configuration: SetupConfiguration?, authMethod: AuthMethod = .classic) {
        self.configuration = configuration
        self.authMethod = authMethod
    }

    func saveSetupConfiguration(_ config: SetupConfiguration) throws { configuration = config }
    func getSetupConfiguration() -> SetupConfiguration? { configuration }
    func isSetupComplete() -> Bool { configuration != nil }
    /// Only drops a client token login, like `SetupRepository`.
    func clearSetupConfiguration() throws {
        if authMethod == .clientToken { configuration = nil }
        clearCallCount += 1
    }
    func updateToken(_ token: String) throws {}
    func updateAlternativeServerURL(_ url: String?) throws {}

    func saveAndValidateConfiguration(
        serverURL: String,
        username: String,
        password: String,
        allowIncompatibleVersionLogin: Bool
    ) async throws -> SetupConfiguration {
        fatalError("Not used by TVSessionStore")
    }

    func getAuthMethod() -> AuthMethod { authMethod }
    func saveAuthMethod(_ method: AuthMethod) throws { authMethod = method }

    func saveClientTokenSetup(serverURL: String, tokenName: String, version: String, allowIncompatibleVersionLogin: Bool) throws {}
    func clearClientTokenData() throws {}
}

/// Reads and clears the same stored configuration, like the real service.
private final class FakeTVConfigurationService: ConfigurationService {
    private let repository: FakeTVSetupRepository

    init(repository: FakeTVSetupRepository) { self.repository = repository }

    func saveConfiguration(serverURL: String, username: String, password: String) async throws {}
    func getConfiguration() -> AppConfiguration? { nil }
    func isConfigured() -> Bool { repository.configuration != nil }
    func clearConfiguration() throws { repository.configuration = nil }
    func refreshToken() async throws -> Bool { false }
}

private final class NoOpDownloadCancelling: PDownloadCancelling {
    private(set) var cancelAllCallCount = 0
    func cancelAll() { cancelAllCallCount += 1 }
}

private extension SetupConfiguration {
    static var stub: SetupConfiguration { .stub() }

    static func stub(token: String? = "oauth-token") -> SetupConfiguration {
        SetupConfiguration(
            serverURL: "https://romm.example.com",
            username: "ilyas",
            password: nil,
            token: token,
            refreshToken: nil,
            setupDate: Date(),
            version: "5.2.0"
        )
    }
}
