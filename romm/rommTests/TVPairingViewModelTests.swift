import Testing
import Foundation
@testable import romm

@MainActor
struct TVPairingViewModelTests {

    private func makeViewModel(
        deviceAuth: FakeDeviceAuthService = FakeDeviceAuthService(),
        setupRepository: RecordingSetupRepository = RecordingSetupRepository(),
        heartbeatRepository: FakeHeartbeatRepository = FakeHeartbeatRepository(),
        sharedSignIn: FakeSharedSignInRepository = FakeSharedSignInRepository()
    ) -> (TVPairingViewModel, FakeDeviceAuthService, RecordingSetupRepository) {
        let viewModel = TVPairingViewModel(
            deviceAuthService: deviceAuth,
            setupRepository: setupRepository,
            heartbeatRepository: heartbeatRepository,
            saveSetupConfigurationUseCase: FakeSaveSetupConfigurationUseCase(),
            sharedSignInRepository: sharedSignIn,
            clientTokenService: ClientTokenAuthService(keychainService: FakeKeychainService())
        )
        return (viewModel, deviceAuth, setupRepository)
    }

    private func makeInitResponse(userCode: String = "ABCD-1234") -> DeviceAuthInitResponse {
        DeviceAuthInitResponse(
            deviceCode: "device-code",
            userCode: userCode,
            verificationPath: "/pair/device",
            verificationPathComplete: "/pair/device?user_code=\(userCode)",
            expiresIn: 600,
            interval: 5
        )
    }

    @Test func startPairingShowsCodeAndQRLinkWhileWaiting() async {
        let (vm, deviceAuth, _) = makeViewModel()
        deviceAuth.initResult = .success(makeInitResponse(userCode: "WXYZ-9"))
        deviceAuth.pollResult = .never // keep it pending so the phase doesn't move on

        vm.serverURL = "https://romm.example.com"
        await vm.startPairing()

        guard case .waitingForApproval(let userCode, let verificationURL) = vm.phase else {
            Issue.record("Expected waitingForApproval, got \(vm.phase)")
            return
        }
        #expect(userCode == "WXYZ-9")
        #expect(verificationURL == "https://romm.example.com/pair/device?user_code=WXYZ-9")

        vm.cancelPairing()
    }

    @Test func startPairingSurfacesInitFailure() async {
        let (vm, deviceAuth, _) = makeViewModel()
        deviceAuth.initResult = .failure(DeviceAuthError.network("Server is unreachable"))

        vm.serverURL = "https://romm.example.com"
        await vm.startPairing()

        #expect(vm.phase == .failed(message: "Server is unreachable"))
    }

    @Test func approvalStoresTokenAndNotifiesPaired() async {
        let (vm, deviceAuth, setupRepository) = makeViewModel()
        deviceAuth.initResult = .success(makeInitResponse())
        deviceAuth.pollResult = .success(DeviceAuthTokenResponse(
            accessToken: "rmm_abc123",
            deviceId: "device-1",
            scopes: ["roms.read"],
            expiresAt: nil
        ))

        var pairedCallCount = 0
        vm.onPaired = { pairedCallCount += 1 }
        vm.serverURL = "https://romm.example.com"

        await vm.startPairing()
        await waitUntil { vm.phase == .paired }

        #expect(vm.phase == .paired)
        #expect(pairedCallCount == 1)
        #expect(setupRepository.savedAuthMethod == .clientToken)
        #expect(setupRepository.savedServerURL == "https://romm.example.com")
    }

    @Test func expiredPairingCanBeRetried() async {
        let (vm, deviceAuth, _) = makeViewModel()
        deviceAuth.initResult = .success(makeInitResponse())
        deviceAuth.pollResult = .failure(DeviceAuthError.expired)

        vm.serverURL = "https://romm.example.com"
        await vm.startPairing()
        await waitUntil {
            if case .failed = vm.phase { return true } else { return false }
        }

        #expect(vm.phase == .failed(message: DeviceAuthError.expired.localizedDescription))

        vm.retry()
        #expect(vm.phase == .enteringServerURL)
    }

    @Test func cancelPairingStopsPollingAndGoesBackToEntry() async {
        let (vm, deviceAuth, _) = makeViewModel()
        deviceAuth.initResult = .success(makeInitResponse())
        deviceAuth.pollResult = .failure(DeviceAuthError.cancelled, afterCancellableDelay: true)

        vm.serverURL = "https://romm.example.com"
        await vm.startPairing()
        vm.cancelPairing()

        #expect(vm.phase == .enteringServerURL)
        // Give the cancelled poll task a moment to finish without clobbering the phase.
        try? await Task.sleep(nanoseconds: 50_000_000)
        #expect(vm.phase == .enteringServerURL)
    }

    @Test func pairingIsBlockedWithAClearMessageWhenTheServerIsTooOld() async {
        let heartbeat = FakeHeartbeatRepository()
        heartbeat.authCapabilitiesResult = HeartbeatRepository.AuthCapabilities(
            classic: true,
            clientTokens: false,
            deviceFlow: false,
            cloudflareBlocked: false,
            unreachable: false
        )
        let (vm, deviceAuth, _) = makeViewModel(heartbeatRepository: heartbeat)
        vm.serverURL = "https://old.example.com"

        await vm.startPairing()

        #expect(vm.phase == .failed(message: "This server doesn't support pairing (RomM 5.0 or newer is needed). "
            + "Use \"Other sign-in options\" below to sign in with a username and password."))
        #expect(deviceAuth.initCallCount == 0) // never reaches the raw pairing request
    }

    @Test func pairingIsBlockedWhenTheServerIsUnreachable() async {
        let heartbeat = FakeHeartbeatRepository()
        heartbeat.authCapabilitiesResult = HeartbeatRepository.AuthCapabilities(
            classic: false,
            clientTokens: false,
            cloudflareBlocked: false,
            unreachable: true
        )
        let (vm, deviceAuth, _) = makeViewModel(heartbeatRepository: heartbeat)
        vm.serverURL = "https://gone.example.com"

        await vm.startPairing()

        #expect(vm.phase == .failed(message: "Server is unreachable. Check the address and try again."))
        #expect(deviceAuth.initCallCount == 0)
    }

    @Test func normalizesABareServerAddressBeforePairing() async {
        let (vm, deviceAuth, _) = makeViewModel()
        deviceAuth.initResult = .success(makeInitResponse())
        deviceAuth.pollResult = .never
        vm.serverURL = "romm.example.com"

        await vm.startPairing()

        #expect(vm.serverURL == "https://romm.example.com")
        vm.cancelPairing()
    }

    @Test func showOtherOptionsSwitchesToClassicLoginSeededWithTheTypedAddress() {
        let (vm, _, _) = makeViewModel()
        vm.serverURL = "https://romm.example.com"

        vm.showOtherOptions()

        #expect(vm.phase == .classicLogin)
        #expect(vm.passwordLoginViewModel.serverURL == "https://romm.example.com")
    }

    @Test func showOtherOptionsWhileWaitingEndsThePairingAndKeepsTheAddress() async {
        let (vm, deviceAuth, setupRepository) = makeViewModel()
        deviceAuth.initResult = .success(makeInitResponse())
        // The approval comes in even though the poll was cancelled.
        deviceAuth.pollResult = .successIgnoringCancellation(DeviceAuthTokenResponse(
            accessToken: "rmm_late",
            deviceId: "device-1",
            scopes: ["roms.read"],
            expiresAt: nil
        ))
        var pairedCallCount = 0
        vm.onPaired = { pairedCallCount += 1 }
        vm.serverURL = "romm.example.com"
        await vm.startPairing()
        await waitUntil { deviceAuth.pollCallCount == 1 }

        vm.showOtherOptions()
        await waitUntil { deviceAuth.finishedPollCount == 1 }
        try? await Task.sleep(nanoseconds: 50_000_000)

        #expect(vm.phase == .classicLogin)
        #expect(vm.passwordLoginViewModel.serverURL == "https://romm.example.com")
        #expect(pairedCallCount == 0)
        #expect(setupRepository.savedAuthMethod == nil)
    }

    @Test func dismissOtherOptionsGoesBackToTheAddressField() {
        let (vm, _, _) = makeViewModel()
        vm.showOtherOptions()

        vm.dismissOtherOptions()

        #expect(vm.phase == .enteringServerURL)
    }

    @Test func signingInWithPasswordNotifiesPairedJustLikeDevicePairing() async {
        let (vm, _, _) = makeViewModel()
        var pairedCallCount = 0
        vm.onPaired = { pairedCallCount += 1 }
        vm.showOtherOptions()
        vm.passwordLoginViewModel.serverURL = "https://romm.example.com"
        vm.passwordLoginViewModel.username = "ilyas"
        vm.passwordLoginViewModel.password = "secret"

        await vm.passwordLoginViewModel.signIn()

        #expect(vm.phase == .paired)
        #expect(pairedCallCount == 1)
    }

    @Test func cannotStartPairingWithoutAServerAddress() {
        let (vm, _, _) = makeViewModel()
        vm.serverURL = "   "
        #expect(vm.canStartPairing == false)
    }

    @Test func aSharedServerURLStartsPairingRightAway() async {
        let sharedSignIn = FakeSharedSignInRepository()
        try? sharedSignIn.saveServerURL("https://shared.example.com")
        let deviceAuth = FakeDeviceAuthService()
        deviceAuth.initResult = .success(makeInitResponse(userCode: "SHARED-1"))
        deviceAuth.pollResult = .never
        let (vm, _, _) = makeViewModel(deviceAuth: deviceAuth, sharedSignIn: sharedSignIn)

        vm.checkSharedSignIn()
        await waitUntil {
            if case .waitingForApproval = vm.phase { return true } else { return false }
        }

        #expect(vm.serverURL == "https://shared.example.com")
        #expect(vm.isSharedServerURL == true)
        guard case .waitingForApproval(let userCode, _) = vm.phase else {
            Issue.record("Expected waitingForApproval, got \(vm.phase)")
            return
        }
        #expect(userCode == "SHARED-1")

        vm.cancelPairing()
    }

    @Test func noSharedServerURLKeepsTheEntryScreenUnchanged() {
        let sharedSignIn = FakeSharedSignInRepository()
        let (vm, _, _) = makeViewModel(sharedSignIn: sharedSignIn)

        vm.checkSharedSignIn()

        #expect(vm.serverURL == "")
        #expect(vm.isSharedServerURL == false)
        #expect(vm.phase == .enteringServerURL)
    }

    @Test func usingAnotherServerClearsTheSharedAddress() async {
        let sharedSignIn = FakeSharedSignInRepository()
        try? sharedSignIn.saveServerURL("https://shared.example.com")
        let deviceAuth = FakeDeviceAuthService()
        deviceAuth.initResult = .success(makeInitResponse())
        deviceAuth.pollResult = .never
        let (vm, _, _) = makeViewModel(deviceAuth: deviceAuth, sharedSignIn: sharedSignIn)

        vm.checkSharedSignIn()
        await waitUntil {
            if case .waitingForApproval = vm.phase { return true } else { return false }
        }

        vm.cancelPairing()

        #expect(vm.serverURL == "")
        #expect(vm.isSharedServerURL == false)
        #expect(vm.phase == .enteringServerURL)

        // A later re-check (foreground, focus) must not immediately re-offer
        // the address the user just declined.
        vm.checkSharedSignIn()
        #expect(vm.serverURL == "")
        #expect(vm.phase == .enteringServerURL)
    }

    private func waitUntil(timeout: Duration = .seconds(1), _ condition: () -> Bool) async {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while !condition() && ContinuousClock.now < deadline {
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }
}

// MARK: - Test doubles

private final class FakeDeviceAuthService: PDeviceAuthService {
    enum PollOutcome {
        case success(DeviceAuthTokenResponse)
        case failure(Error, afterCancellableDelay: Bool = false)
        /// Never resolves on its own, so the view model stays in `waitingForApproval`
        /// until the test cancels it.
        case never
        /// Delivers the token once the poll is cancelled.
        case successIgnoringCancellation(DeviceAuthTokenResponse)
    }

    var initResult: Result<DeviceAuthInitResponse, Error> = .failure(DeviceAuthError.invalidURL)
    var pollResult: PollOutcome = .never
    private(set) var initCallCount = 0
    private(set) var pollCallCount = 0
    private(set) var finishedPollCount = 0

    func initPairing(serverURL: String, scopes: [String]) async throws -> DeviceAuthInitResponse {
        initCallCount += 1
        return try initResult.get()
    }

    func verificationURL(serverURL: String, init response: DeviceAuthInitResponse) -> URL? {
        URL(string: "\(serverURL)\(response.verificationPathComplete)")
    }

    func pollForToken(serverURL: String, init response: DeviceAuthInitResponse) async throws -> DeviceAuthTokenResponse {
        pollCallCount += 1
        defer { finishedPollCount += 1 }
        switch pollResult {
        case .success(let token):
            return token
        case .failure(let error, let afterCancellableDelay):
            if afterCancellableDelay {
                // Mirrors the real service: a cancelled wait is reported as
                // `DeviceAuthError.cancelled`, not a raw `CancellationError`.
                do {
                    try await Task.sleep(nanoseconds: 60_000_000_000)
                } catch {
                    throw DeviceAuthError.cancelled
                }
            }
            throw error
        case .never:
            try await Task.sleep(nanoseconds: 60_000_000_000)
            throw DeviceAuthError.cancelled
        case .successIgnoringCancellation(let token):
            try? await Task.sleep(nanoseconds: 60_000_000_000)
            return token
        }
    }
}

private final class RecordingSetupRepository: PSetupRepository {
    private(set) var savedServerURL: String?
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
        fatalError("Not used by the tvOS pairing flow")
    }

    func getAuthMethod() -> AuthMethod { savedAuthMethod ?? .classic }
    func saveAuthMethod(_ method: AuthMethod) throws { savedAuthMethod = method }

    func saveClientTokenSetup(serverURL: String, tokenName: String, version: String, allowIncompatibleVersionLogin: Bool) throws {
        savedServerURL = serverURL
        savedAuthMethod = .clientToken
        configuration = SetupConfiguration(
            serverURL: serverURL,
            username: tokenName,
            password: nil,
            token: nil,
            refreshToken: nil,
            setupDate: Date(),
            version: version
        )
    }

    func clearClientTokenData() throws {}
}
