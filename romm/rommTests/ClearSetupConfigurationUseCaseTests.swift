import Testing
import Foundation
@testable import romm

/// Every iPhone sign-out path funnels through this use case, so it's also
/// where the Apple TV's shared iCloud item must be removed (#266).
struct ClearSetupConfigurationUseCaseTests {
    @Test func clearsTheSharedSignInItemAlongsideTheRest() throws {
        let setupRepository = RecordingSetupRepository()
        let configurationService = RecordingConfigurationService()
        let sharedSignIn = FakeSharedSignInRepository()
        try sharedSignIn.saveServerURL("https://romm.example.com")

        let useCase = ClearSetupConfigurationUseCase(
            setupRepository: setupRepository,
            configurationService: configurationService,
            sharedSignInRepository: sharedSignIn
        )

        try useCase.execute()

        #expect(setupRepository.clearCallCount == 1)
        #expect(configurationService.clearCallCount == 1)
        #expect(sharedSignIn.clearCallCount == 1)
        #expect(sharedSignIn.getServerURL() == nil)
    }

    /// A Keychain hiccup while clearing the shared item must not surface as a
    /// thrown error, since the real sign-out (setup + configuration) already
    /// happened above it and callers reset their state only when this
    /// succeeds.
    @Test func aSharedSignInClearFailureDoesNotFailTheWholeSignOut() throws {
        let setupRepository = RecordingSetupRepository()
        let configurationService = RecordingConfigurationService()
        let sharedSignIn = FakeSharedSignInRepository()
        sharedSignIn.clearError = SharedSignInRepositoryError.deletionFailed(-1)

        let useCase = ClearSetupConfigurationUseCase(
            setupRepository: setupRepository,
            configurationService: configurationService,
            sharedSignInRepository: sharedSignIn
        )

        try useCase.execute()

        #expect(setupRepository.clearCallCount == 1)
        #expect(configurationService.clearCallCount == 1)
        #expect(sharedSignIn.clearCallCount == 1)
    }
}

private final class RecordingSetupRepository: PSetupRepository {
    private(set) var clearCallCount = 0

    func saveSetupConfiguration(_ config: SetupConfiguration) throws {}
    func getSetupConfiguration() -> SetupConfiguration? { nil }
    func isSetupComplete() -> Bool { false }
    func clearSetupConfiguration() throws { clearCallCount += 1 }
    func updateToken(_ token: String) throws {}
    func updateAlternativeServerURL(_ url: String?) throws {}
    func saveAndValidateConfiguration(
        serverURL: String,
        username: String,
        password: String,
        allowIncompatibleVersionLogin: Bool
    ) async throws -> SetupConfiguration {
        fatalError("Not used")
    }
    func getAuthMethod() -> AuthMethod { .classic }
    func saveAuthMethod(_ method: AuthMethod) throws {}
    func saveClientTokenSetup(serverURL: String, tokenName: String, version: String, allowIncompatibleVersionLogin: Bool) throws {}
    func clearClientTokenData() throws {}
}

private final class RecordingConfigurationService: ConfigurationService {
    private(set) var clearCallCount = 0

    func saveConfiguration(serverURL: String, username: String, password: String) async throws {}
    func getConfiguration() -> AppConfiguration? { nil }
    func isConfigured() -> Bool { false }
    func clearConfiguration() throws { clearCallCount += 1 }
    func refreshToken() async throws -> Bool { false }
}
