import Foundation
import Testing
@testable import romm

@MainActor
struct ActivateServerDataUseCaseTests {
    private let oldURL = "http://192.168.1.5:8080"
    private let newURL = "https://romm.example"

    private func makeUseCase(
        _ device: TestDevice, url: String, alternative: String? = nil, client: DeviceClient? = nil,
        downloads: PDownloadCancelling? = nil, user: FakeAuthRepository = signedInUser(), signInAt: Date = Date()
    ) -> ActivateServerDataUseCase {
        ActivateServerDataUseCase(
            setupRepository: SignedInSetup(url: url, alternative: alternative, signInAt: signInAt),
            authRepository: user, apiClient: client ?? DeviceClient(), serverData: device.serverData,
            downloads: downloads ?? IdleDownloads()
        )
    }

    private func deviceSignedInToOldServer(deviceId: String?) throws -> (device: TestDevice, serverId: String?) {
        let device = try TestDevice()
        device.userDefaults.set(deviceId, forKey: "sync.deviceId")
        device.signIn(to: oldURL)
        if let deviceId { device.serverData.recordDevice(id: deviceId) }
        return (device, device.serverData.currentServerId)
    }

    @Test func theFirstServerNeedsNoQuestion() async throws {
        let device = try TestDevice()
        #expect(await makeUseCase(device, url: oldURL).execute() == .activated(isSwitch: false))
        #expect(await makeUseCase(device, url: oldURL + "/").execute() == .activated(isSwitch: false))
    }

    @Test func aSharedAlternativeAddressIsTheSameServer() async throws {
        let (device, serverId) = try deviceSignedInToOldServer(deviceId: nil)
        let result = await makeUseCase(device, url: newURL, alternative: oldURL).execute()
        #expect(result == .activated(isSwitch: false))
        #expect(device.serverData.currentServerId == serverId)
    }

    @Test func aServerThatKnowsThisDeviceIsTheSameAtANewAddress() async throws {
        let (device, serverId) = try deviceSignedInToOldServer(deviceId: "device-1")
        let client = DeviceClient(knownDeviceId: "device-1")
        #expect(await makeUseCase(device, url: newURL, client: client).execute() == .activated(isSwitch: false))
        #expect(device.serverData.currentServerId == serverId)
    }

    @Test func aServerThatDoesNotKnowThisDeviceIsAnotherOne() async throws {
        let (device, serverId) = try deviceSignedInToOldServer(deviceId: "device-1")
        #expect(await makeUseCase(device, url: newURL).execute() == .activated(isSwitch: true))
        #expect(device.serverData.currentServerId != serverId)
    }

    @Test func downloadsOfTheOldServerStopBeforeTheSwitch() async throws {
        let (device, serverId) = try deviceSignedInToOldServer(deviceId: "device-1")
        let downloads = DownloadsSpy { device.serverData.currentServerId }

        _ = await makeUseCase(device, url: oldURL, downloads: downloads).execute()
        #expect(downloads.serversWhenCancelled.isEmpty)
        _ = await makeUseCase(device, url: newURL, downloads: downloads).execute()
        #expect(downloads.serversWhenCancelled == [serverId])
    }

    @Test(arguments: [true, false])
    func withoutADeviceIdTheUserDecides(isSame: Bool) async throws {
        let (device, serverId) = try deviceSignedInToOldServer(deviceId: nil)
        let useCase = makeUseCase(device, url: newURL)

        let question = SignInQuestion.sameServer(serverId: try #require(serverId), previousURL: oldURL)
        #expect(await useCase.execute() == .needsAnswer(question))
        // Nothing is decided before the answer.
        #expect(device.serverData.currentServerId == serverId)

        _ = await useCase.answer(.sameServer(isSame))
        #expect((device.serverData.currentServerId == serverId) == isSame)
        #expect(await useCase.execute() == .activated(isSwitch: false))
    }

    @Test func anErrorIsNotTakenForADifferentServer() async throws {
        let (device, _) = try deviceSignedInToOldServer(deviceId: "device-1")
        let client = DeviceClient(error: APIClientError.invalidResponse(403, "Forbidden"))
        guard case .needsAnswer = await makeUseCase(device, url: newURL, client: client).execute() else {
            Issue.record("expected a question")
            return
        }
    }
}

final class DeviceClient: StubRommAPIClient, @unchecked Sendable {
    private let knownDeviceId: String?
    private let error: Error?

    init(knownDeviceId: String? = nil, error: Error? = nil) {
        self.knownDeviceId = knownDeviceId
        self.error = error
    }

    override func getDevice(id: String) async throws -> DeviceSchema {
        if let error { throw error }
        guard id == knownDeviceId else { throw APIClientError.invalidResponse(404, "Device not found") }
        return DeviceSchema(id: id)
    }
}

/// Answers who is signed in, `nil` for a server that is out of reach.
func signedInUser(_ id: Int? = 1, name: String? = nil, error: Error? = nil) -> FakeAuthRepository {
    let repository = FakeAuthRepository()
    if let error {
        repository.getCurrentUserResult = .failure(error)
    } else if let id {
        repository.getCurrentUserResult = .success(user(id, name: name))
    } else {
        repository.getCurrentUserResult = .failure(AuthError.networkError)
    }
    return repository
}

func user(_ id: Int, name: String? = nil) -> User {
    User(id: id, username: name ?? "user\(id)", email: "", role: .viewer, avatarPath: nil, enabled: true)
}

final class SignedInSetup: PSetupRepository {
    private let config: SetupConfiguration

    init(url: String, alternative: String? = nil, signInAt: Date = Date()) {
        var config = SetupConfiguration(
            serverURL: url, username: "demo", password: nil, token: "token", refreshToken: nil,
            setupDate: signInAt, version: "1.0"
        )
        config.alternativeServerURL = alternative
        self.config = config
    }

    func getSetupConfiguration() -> SetupConfiguration? { config }
    func saveSetupConfiguration(_ config: SetupConfiguration) throws {}
    func isSetupComplete() -> Bool { true }
    func clearSetupConfiguration() throws {}
    func updateToken(_ token: String) throws {}
    func updateAlternativeServerURL(_ url: String?) throws {}
    func saveAndValidateConfiguration(
        serverURL: String, username: String, password: String, allowIncompatibleVersionLogin: Bool
    ) async throws -> SetupConfiguration { config }
    func getAuthMethod() -> AuthMethod { .classic }
    func saveAuthMethod(_ method: AuthMethod) throws {}
    func saveClientTokenSetup(serverURL: String, tokenName: String, version: String, allowIncompatibleVersionLogin: Bool) throws {}
    func clearClientTokenData() throws {}
}

private final class DownloadsSpy: PDownloadCancelling {
    private let currentServerId: () -> String?
    private(set) var serversWhenCancelled: [String?] = []

    init(currentServerId: @escaping () -> String?) { self.currentServerId = currentServerId }

    func cancelAll() { serversWhenCancelled.append(currentServerId()) }
    func clearCompleted() {}
}
