import Foundation
import Testing
@testable import romm

@MainActor
struct SubmitPlaySessionsUseCaseTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)
    private let store = PlaySessionStore(rootDirectory: FileManager.default.temporaryDirectory
        .appendingPathComponent("SubmitPlaySessionsTests-\(UUID().uuidString)", isDirectory: true))
    private let repository = FakePlaySessionRepository()
    private let device = FakePlaySessionDevice()
    private let setup = LoginSetupRepository()
    private let tokens = FakeTokenProvider()

    private func makeUseCase() -> SubmitPlaySessionsUseCase {
        SubmitPlaySessionsUseCase(
            store: store,
            repository: repository,
            syncDevice: device,
            setupRepository: setup,
            tokenProvider: tokens,
            now: { now }
        )
    }

    @discardableResult
    private func queue(romId: Int, startOffset: TimeInterval = -100, isFinished: Bool = true) -> PlaySession {
        let start = now.addingTimeInterval(startOffset)
        let session = PlaySession(
            id: UUID(), romId: romId, loginDate: setup.loginDate,
            startTime: start, endTime: start.addingTimeInterval(60), durationMs: 50_000, isFinished: isFinished
        )
        store.save(session)
        return session
    }

    @Test func sendsFinishedSessionsWithTheDeviceAndForgetsThem() async {
        queue(romId: 1)
        queue(romId: 2, isFinished: false)

        await makeUseCase().execute()

        #expect(repository.batches.map { $0.map(\.romId) } == [[1]])
        #expect(repository.deviceIds == ["device-1"])
        #expect(store.finishedSessions().isEmpty)
    }

    @Test func keepsEverythingWhileTheServerIsUnreachable() async {
        queue(romId: 1)
        repository.isReachable = false
        let useCase = makeUseCase()

        await useCase.execute()
        #expect(repository.batches.isEmpty)

        repository.isReachable = true
        await useCase.execute()
        #expect(repository.batches.map { $0.map(\.romId) } == [[1]])
        #expect(store.finishedSessions().isEmpty)
    }

    @Test func aFailedRequestSendsTheSameSessionAgain() async {
        let session = queue(romId: 1)
        repository.error = APIClientError.invalidResponse(500, "")
        let useCase = makeUseCase()

        await useCase.execute()
        #expect(store.finishedSessions() == [session])

        repository.error = nil
        await useCase.execute()
        #expect(repository.batches == [[session], [session]])
        #expect(store.finishedSessions().isEmpty)
    }

    @Test func sendsNothingToAnOldServer() async {
        queue(romId: 1)
        device.availability = .serverTooOld(version: "4.8.1")

        await makeUseCase().execute()

        #expect(repository.batches.isEmpty)
        #expect(store.finishedSessions().count == 1)
    }

    @Test func asksTheServerNothingWithoutTheScope() async {
        queue(romId: 1)
        tokens.hasScopeResult = false

        await makeUseCase().execute()

        #expect(repository.batches.isEmpty)
        #expect(repository.userIdRequests == 0)
    }

    @Test func splitsLongQueues() async {
        for index in 0..<230 { queue(romId: index, startOffset: TimeInterval(index - 1_000)) }

        await makeUseCase().execute()

        #expect(repository.batches.map(\.count) == [100, 100, 30])
        #expect(store.finishedSessions().isEmpty)
    }

    @Test func oneRefusedSessionDoesNotHoldBackTheOthers() async {
        for romId in 1...7 { queue(romId: romId, startOffset: TimeInterval(romId - 1_000)) }
        repository.unprocessableRomIds = [4]

        await makeUseCase().execute()

        #expect(repository.storedRomIds == [1, 2, 3, 5, 6, 7])
        #expect(store.finishedSessions().isEmpty)
    }

    @Test func keepsARejectedSessionOnlyWhileTheClockCouldBeSlightlyOff() async {
        queue(romId: 1, startOffset: 600)
        queue(romId: 2, startOffset: 30 * 24 * 60 * 60)
        repository.rejectedRomIds = [1, 2]

        await makeUseCase().execute()

        #expect(store.finishedSessions().map(\.romId) == [1])
    }

    // MARK: - Accounts

    @Test func neverSendsTheTimeOfAnotherAccount() async {
        repository.userId = 1
        let useCase = makeUseCase()
        await useCase.execute()
        queue(romId: 1)

        setup.signIn()
        repository.userId = 2
        queue(romId: 2)
        await useCase.execute()
        #expect(repository.storedRomIds == [2])

        setup.signIn()
        repository.userId = 1
        await useCase.execute()
        #expect(repository.storedRomIds == [2, 1])
    }

    @Test func theSameUserIdOnAnotherServerIsAnotherAccount() async {
        queue(romId: 1)
        repository.error = APIClientError.invalidResponse(500, "")
        let useCase = makeUseCase()
        await useCase.execute()

        setup.signIn(serverURL: "https://other.example")
        repository.error = nil
        await useCase.execute()

        #expect(repository.storedRomIds.isEmpty)
    }

    // MARK: - Device

    @Test func registersAgainWhenTheServerDoesNotKnowTheDevice() async {
        queue(romId: 1)
        repository.unknownDeviceIds = ["device-1"]

        await makeUseCase().execute()

        #expect(repository.deviceIds == ["device-2"])
    }

    /// Sent now, a leftover device would be dropped by the server for good.
    @Test func waitsWhenTheDeviceCannotBeChecked() async {
        queue(romId: 1)
        repository.deviceCheckError = APIClientError.networkError(URLError(.timedOut))
        let useCase = makeUseCase()

        await useCase.execute()
        #expect(repository.batches.isEmpty)
        #expect(device.registrations == 1)

        repository.deviceCheckError = nil
        await useCase.execute()
        #expect(repository.deviceIds == ["device-1"])
        #expect(store.finishedSessions().isEmpty)
    }

    @Test func registersAgainOnlyOncePerSignIn() async {
        queue(romId: 1)
        repository.unknownDeviceIds = ["device-1", "device-2", "device-3"]
        repository.error = APIClientError.invalidResponse(404, "")
        let useCase = makeUseCase()

        await useCase.execute()
        await useCase.execute()

        #expect(device.registrations == 2)
        #expect(repository.deviceIds == ["device-2"], "An unknown device must not be sent")
        #expect(store.finishedSessions().count == 1)
    }

    /// Going back to the first account finds the device of the second one.
    @Test func everyAccountSwitchGetsItsOwnDevice() async {
        let useCase = makeUseCase()
        repository.userId = 1
        await useCase.execute()
        queue(romId: 1)

        setup.signIn()
        repository.userId = 2
        queue(romId: 2)
        repository.unknownDeviceIds = ["device-1"]
        await useCase.execute()

        setup.signIn()
        repository.userId = 1
        repository.unknownDeviceIds = ["device-2"]
        await useCase.execute()

        #expect(repository.storedRomIds == [2, 1])
        #expect(repository.deviceIds == ["device-2", "device-3"])
    }

    @Test func waitsForADeviceInsteadOfSendingWithoutOne() async {
        queue(romId: 1)
        device.canRegister = false

        await makeUseCase().execute()

        #expect(repository.batches.isEmpty)
        #expect(store.finishedSessions().count == 1)
    }

    // MARK: - Concurrency

    @Test func aSessionFinishedDuringASubmissionGoesOutRightAfterIt() async {
        queue(romId: 1)
        let useCase = makeUseCase()
        var second: Task<Void, Never>?
        repository.onSubmit = { [repository] in
            repository.onSubmit = nil
            queue(romId: 2)
            second = Task { await useCase.execute() }
            await Task.yield()
        }

        await useCase.execute()
        await second?.value

        #expect(repository.storedRomIds == [1, 2])
        #expect(store.finishedSessions().isEmpty)
    }
}

struct PlaySessionRequestTests {
    private func session(romId: Int) -> PlaySession {
        PlaySession(
            id: UUID(), romId: romId, loginDate: Date(),
            startTime: Date(timeIntervalSince1970: 1_700_000_000),
            endTime: Date(timeIntervalSince1970: 1_700_000_090.9),
            durationMs: 65_500, isFinished: true
        )
    }

    @Test func sendsWhatTheServerExpects() async throws {
        let (client, host) = makeStubbedClient()
        URLProtocolStubRegistry.shared.setResponse(
            StubbedResponse(statusCode: 201, body: Data("""
            {"results": [{"index": 0, "status": "created", "id": 5, "detail": null}], "created_count": 1, "skipped_count": 0}
            """.utf8)),
            forHost: host
        )

        let results = try await PlaySessionRepository(apiClient: client).submit([session(romId: 3)], deviceId: "device-1")

        #expect(results == [.stored])
        let request = try #require(URLProtocolStubRegistry.shared.recordedRequest(forHost: host))
        #expect(request.httpMethod == "POST")
        #expect(request.url.path == "/api/play-sessions")
        let body = try #require(request.jsonBody)
        #expect(body["device_id"] as? String == "device-1")
        let entry = try #require((body["sessions"] as? [[String: Any]])?.first)
        #expect(entry["rom_id"] as? Int == 3)
        #expect(entry["start_time"] as? String == "2023-11-14T22:13:20Z")
        #expect(entry["end_time"] as? String == "2023-11-14T22:14:50Z")
        #expect(entry["duration_ms"] as? Int == 65_500)
    }

    /// The server answers in its own order, rejected sessions first.
    @Test func matchesResultsByIndex() async throws {
        let (client, host) = makeStubbedClient()
        URLProtocolStubRegistry.shared.setResponse(
            StubbedResponse(statusCode: 201, body: Data("""
            {"results": [
              {"index": 2, "status": "error", "detail": "end_time is too far in the future"},
              {"index": 1, "status": "duplicate"},
              {"index": 0, "status": "created", "id": 5}
            ], "created_count": 1, "skipped_count": 2}
            """.utf8)),
            forHost: host
        )

        let results = try await PlaySessionRepository(apiClient: client)
            .submit((0..<4).map(session), deviceId: "device-1")

        #expect(results == [.stored, .stored, .rejected, nil])
    }

    @Test(arguments: [(200, true), (404, false), (403, true), (500, nil)])
    func aFailedCheckSaysNothingAboutTheDevice(statusCode: Int, isKnown: Bool?) async {
        let (client, host) = makeStubbedClient()
        URLProtocolStubRegistry.shared.setResponse(
            StubbedResponse(statusCode: statusCode, body: Data(#"{"id": "device-1"}"#.utf8)),
            forHost: host
        )

        #expect(await (try? PlaySessionRepository(apiClient: client).isDeviceKnown(id: "device-1")) == isKnown)
    }
}

// MARK: - Fakes

@MainActor
private final class FakePlaySessionRepository: PPlaySessionRepository {
    var isReachable = true
    var userId = 1
    var error: Error?
    var unprocessableRomIds: Set<Int> = []
    var rejectedRomIds: Set<Int> = []
    var unknownDeviceIds: Set<String> = []
    var deviceCheckError: Error?
    var onSubmit: (() async -> Void)?

    private(set) var userIdRequests = 0
    private(set) var batches: [[PlaySession]] = []
    private(set) var deviceIds: [String] = []
    private(set) var storedRomIds: [Int] = []

    func isServerReachable() async -> Bool { isReachable }

    func currentUserId() async throws -> Int {
        userIdRequests += 1
        return userId
    }

    func isDeviceKnown(id: String) async throws -> Bool {
        if let deviceCheckError { throw deviceCheckError }
        return !unknownDeviceIds.contains(id)
    }

    func submit(_ sessions: [PlaySession], deviceId: String) async throws -> [PlaySessionSubmitResult?] {
        batches.append(sessions)
        deviceIds.append(deviceId)
        await onSubmit?()
        if let error { throw error }
        guard unprocessableRomIds.isDisjoint(with: sessions.map(\.romId)) else {
            throw APIClientError.invalidResponse(422, "end_time must be after start_time")
        }
        return sessions.map { session in
            guard !rejectedRomIds.contains(session.romId) else { return .rejected }
            storedRomIds.append(session.romId)
            return .stored
        }
    }
}

@MainActor
private final class FakePlaySessionDevice: PSyncDeviceRepository {
    var availability: SyncAPIAvailability = .available
    var canRegister = true
    private(set) var registrations = 0
    private var storedId: String?

    func syncAPIAvailability() async -> SyncAPIAvailability { availability }
    func snapshotSyncAvailable() async -> Bool { false }
    func deviceId() async -> String? {
        if storedId == nil, canRegister {
            registrations += 1
            storedId = "device-\(registrations)"
        }
        return storedId
    }
    func forgetDevice() { storedId = nil }
    func completeSyncSession(sessionId: String, operationsCompleted: Int, operationsFailed: Int) async throws {}
}

/// Only the server address and the date of the sign-in matter here.
@MainActor
private final class LoginSetupRepository: PSetupRepository {
    private(set) var loginDate = Date(timeIntervalSince1970: 100)
    private var serverURL = "https://example.org"

    func signIn(serverURL: String = "https://example.org") {
        loginDate += 100
        self.serverURL = serverURL
    }

    func getSetupConfiguration() -> SetupConfiguration? {
        SetupConfiguration(
            serverURL: serverURL, username: "Browser Sign-In", password: nil, token: nil,
            refreshToken: nil, setupDate: loginDate, version: "1"
        )
    }

    func saveSetupConfiguration(_ config: SetupConfiguration) throws {}
    func isSetupComplete() -> Bool { true }
    func clearSetupConfiguration() throws {}
    func updateToken(_ token: String) throws {}
    func updateAlternativeServerURL(_ url: String?) throws {}
    func saveAndValidateConfiguration(
        serverURL: String, username: String, password: String, allowIncompatibleVersionLogin: Bool
    ) async throws -> SetupConfiguration {
        fatalError("Not used")
    }
    func getAuthMethod() -> AuthMethod { .clientToken }
    func saveAuthMethod(_ method: AuthMethod) throws {}
    func saveClientTokenSetup(serverURL: String, tokenName: String, version: String, allowIncompatibleVersionLogin: Bool) throws {}
    func clearClientTokenData() throws {}
}
