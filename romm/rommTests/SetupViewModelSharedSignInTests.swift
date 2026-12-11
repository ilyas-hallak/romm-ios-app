import Testing
import Foundation
@testable import romm

/// After any successful sign-in, the iPhone shares the server URL (never
/// credentials or tokens) through a synchronizable iCloud Keychain item, so
/// the Apple TV app can start pairing with it already filled in (#266).
@MainActor
struct SetupViewModelSharedSignInTests {
    private func makeViewModel(sharedSignIn: FakeSharedSignInRepository) -> SetupViewModel {
        let factory = SharedSignInTestFactory(sharedSignInRepository: sharedSignIn)
        return SetupViewModel(factory: factory)
    }

    @Test func sharesOnlyTheServerURLAfterASuccessfulLogin() {
        let sharedSignIn = FakeSharedSignInRepository()
        let viewModel = makeViewModel(sharedSignIn: sharedSignIn)
        viewModel.serverURL = "https://romm.example.com"

        viewModel.shareServerURLWithAppleTV()

        #expect(sharedSignIn.savedServerURL == "https://romm.example.com")
        #expect(sharedSignIn.saveCallCount == 1)
    }
}

private final class SharedSignInTestFactory: MockDependencyFactory {
    init(sharedSignInRepository: PSharedSignInRepository) {
        super.init(
            setupRepository: NoOpSetupRepository(),
            sharedSignInRepository: sharedSignInRepository
        )
    }
}

/// Only here so `SetupViewModel.init` can build its (unused in this test)
/// setup-configuration use cases without tripping the factory's fatalError.
private final class NoOpSetupRepository: PSetupRepository {
    func saveSetupConfiguration(_ config: SetupConfiguration) throws {}
    func getSetupConfiguration() -> SetupConfiguration? { nil }
    func isSetupComplete() -> Bool { false }
    func clearSetupConfiguration() throws {}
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
