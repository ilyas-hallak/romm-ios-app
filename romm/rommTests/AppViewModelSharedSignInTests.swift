import Testing
import Foundation
@testable import romm

/// At app start, while already signed in, the shared iCloud Keychain item
/// gets refreshed as well, so an address change picked up elsewhere still
/// reaches the Apple TV (#266).
@MainActor
struct AppViewModelSharedSignInTests {
    @Test func sharesTheServerURL() {
        let sharedSignIn = FakeSharedSignInRepository()
        let factory = SharedSignInTestFactory(sharedSignInRepository: sharedSignIn)
        let viewModel = AppViewModel(factory: factory, notificationCenter: NotificationCenter())

        viewModel.shareServerURLWithAppleTV("https://romm.example.com")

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

/// Only here so `AppViewModel.init` can build its (unused in this test)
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
