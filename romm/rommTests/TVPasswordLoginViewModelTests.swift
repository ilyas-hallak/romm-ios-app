import Testing
import Foundation
@testable import romm

@MainActor
struct TVPasswordLoginViewModelTests {

    private func makeViewModel(
        serverURL: String = "https://romm.example.com",
        saveSetupConfigurationUseCase: FakeSaveSetupConfigurationUseCase = FakeSaveSetupConfigurationUseCase(),
        setupRepository: RecordingClassicSetupRepository = RecordingClassicSetupRepository(),
        heartbeatRepository: FakeHeartbeatRepository = FakeHeartbeatRepository()
    ) -> (TVPasswordLoginViewModel, FakeSaveSetupConfigurationUseCase, RecordingClassicSetupRepository) {
        let viewModel = TVPasswordLoginViewModel(
            serverURL: serverURL,
            saveSetupConfigurationUseCase: saveSetupConfigurationUseCase,
            setupRepository: setupRepository,
            heartbeatRepository: heartbeatRepository
        )
        return (viewModel, saveSetupConfigurationUseCase, setupRepository)
    }

    @Test func cannotSignInWithoutUsernameOrPassword() {
        let (vm, _, _) = makeViewModel()
        vm.username = "ilyas"
        #expect(!vm.canSignIn) // no password yet

        vm.password = "secret"
        #expect(vm.canSignIn)
    }

    @Test func successfulLoginSavesClassicAuthMethodAndNotifies() async {
        let (vm, saveUseCase, setupRepository) = makeViewModel()
        vm.username = "ilyas"
        vm.password = "secret"

        var signedInCallCount = 0
        vm.onSignedIn = { signedInCallCount += 1 }

        await vm.signIn()

        #expect(saveUseCase.callCount == 1)
        #expect(saveUseCase.lastUsername == "ilyas")
        #expect(saveUseCase.lastPassword == "secret")
        #expect(setupRepository.savedAuthMethod == .classic)
        #expect(signedInCallCount == 1)
        #expect(vm.errorMessage == nil)
        #expect(!vm.isSigningIn)
    }

    @Test func addsHTTPSToABareServerAddressBeforeSigningIn() async {
        let (vm, saveUseCase, _) = makeViewModel(serverURL: "romm.example.com")
        vm.username = "ilyas"
        vm.password = "secret"

        await vm.signIn()

        #expect(vm.serverURL == "https://romm.example.com")
        #expect(saveUseCase.lastServerURL == "https://romm.example.com")
    }

    @Test func surfacesTheUnderlyingErrorWhenLoginFails() async {
        let saveUseCase = FakeSaveSetupConfigurationUseCase()
        saveUseCase.result = .failure(LoginFailed())
        let (vm, _, setupRepository) = makeViewModel(saveSetupConfigurationUseCase: saveUseCase)
        vm.username = "ilyas"
        vm.password = "wrong"

        await vm.signIn()

        #expect(vm.errorMessage != nil)
        #expect(setupRepository.savedAuthMethod == nil)
    }

    @Test func disabledLoginIsReportedWithoutEverCallingTheUseCase() async {
        let heartbeat = FakeHeartbeatRepository()
        heartbeat.authCapabilitiesResult = HeartbeatRepository.AuthCapabilities(
            classic: false,
            clientTokens: true,
            cloudflareBlocked: false,
            unreachable: false
        )
        let (vm, saveUseCase, _) = makeViewModel(heartbeatRepository: heartbeat)
        vm.username = "ilyas"
        vm.password = "secret"

        await vm.signIn()

        #expect(vm.errorMessage == "Username and password sign-in is disabled on this server.")
        #expect(saveUseCase.callCount == 0)
    }

    @Test func unreachableServerIsReportedClearly() async {
        let heartbeat = FakeHeartbeatRepository()
        heartbeat.authCapabilitiesResult = HeartbeatRepository.AuthCapabilities(
            classic: false,
            clientTokens: false,
            cloudflareBlocked: false,
            unreachable: true
        )
        let (vm, saveUseCase, _) = makeViewModel(heartbeatRepository: heartbeat)
        vm.username = "ilyas"
        vm.password = "secret"

        await vm.signIn()

        #expect(vm.errorMessage == "Server is unreachable. Check the address and try again.")
        #expect(saveUseCase.callCount == 0)
    }
}

private struct LoginFailed: Error, LocalizedError {
    var errorDescription: String? { "Invalid username or password" }
}

private final class RecordingClassicSetupRepository: PSetupRepository {
    private(set) var savedAuthMethod: AuthMethod?
    private var configuration: SetupConfiguration?

    func saveSetupConfiguration(_ config: SetupConfiguration) throws { configuration = config }
    func getSetupConfiguration() -> SetupConfiguration? { configuration }
    func isSetupComplete() -> Bool { configuration != nil }
    func clearSetupConfiguration() throws { configuration = nil }
    func updateToken(_ token: String) throws {}
    func updateAlternativeServerURL(_ url: String?) throws {}

    func saveAndValidateConfiguration(
        serverURL: String,
        username: String,
        password: String,
        allowIncompatibleVersionLogin: Bool
    ) async throws -> SetupConfiguration {
        fatalError("Not used by TVPasswordLoginViewModel, which goes through the use case")
    }

    func getAuthMethod() -> AuthMethod { savedAuthMethod ?? .classic }
    func saveAuthMethod(_ method: AuthMethod) throws { savedAuthMethod = method }

    func saveClientTokenSetup(serverURL: String, tokenName: String, version: String, allowIncompatibleVersionLogin: Bool) throws {}
    func clearClientTokenData() throws {}
}
