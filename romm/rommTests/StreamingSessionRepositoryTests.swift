import Foundation
import Testing
@testable import romm

@MainActor
struct StreamingSessionRepositoryTests {
    private static let claimedAt = "2026-12-29T12:00:00+00:00"
    private static let session = StreamingSession(platform: "ps2", container: "ps2/a b", claimedAt: claimedAt)
    private static let ownSession = StreamingSession(platform: "ps2", container: nil, claimedAt: claimedAt)

    // MARK: - Availability

    @Test func readsWhatTheServerStreams() async throws {
        let (repository, _) = makeRepository(200, """
        {"enabled":true,"emulator_labels":{},"containers":[
        {"platform":"ps2","emulator":"pcsx2","supports_memory_cards":true,"supports_live_states":false}]}
        """)
        let ps2 = StreamingAvailability.Platform(emulator: "pcsx2", supportsMemoryCards: true, supportsLiveStates: false)
        #expect(try await repository.availability() == StreamingAvailability(platforms: ["ps2": ps2]))
    }

    @Test func ignoresTheCaseOfAPlatform() async throws {
        let (repository, _) = makeRepository(200, Self.config(["PS2"]))
        #expect(try await repository.availability().platform("ps2") != nil)
    }

    @Test(arguments: [
        (200, #"{"enabled":false,"containers":[],"emulator_labels":{}}"#),
        (403, #"{"detail":"Forbidden"}"#),
        (404, #"{"detail":"Not Found"}"#),
    ])
    func countsAsUnavailable(statusCode: Int, body: String) async throws {
        let (repository, _) = makeRepository(statusCode, body)
        #expect(try await repository.availability() == .unavailable)
    }

    @Test func doesNotAskAnOlderServer() async throws {
        let (repository, host) = makeRepository(200, Self.config(["ps2"]), serverVersion: "5.4.9")
        #expect(try await repository.availability() == .unavailable)
        #expect(URLProtocolStubRegistry.shared.recordedRequest(forHost: host) == nil)
    }

    @Test func aServerErrorIsNotUnavailable() async {
        let (repository, _) = makeRepository(500, "")
        await #expect(throws: APIClientError.self) { try await repository.availability() }
    }

    // MARK: - Claim

    @Test func claimsAGame() async throws {
        let (repository, host) = makeRepository(202, """
        {"platform":"ps2","container":"ps2/a b","label":"PS2","rom_name":"Game","claimed_at":"\(Self.claimedAt)"}
        """)

        #expect(try await repository.claim(romId: 7, memoryCard: nil) == Self.session)

        let request = try #require(URLProtocolStubRegistry.shared.recordedRequest(forHost: host))
        #expect(request.url.path == "/api/streaming/sessions")
        #expect(request.jsonBody?["rom_id"] as? Int == 7)
        #expect(request.jsonBody?.keys.contains("card_import") == false)
    }

    @Test(arguments: [(MemoryCardDecision.keep, "adopt"), (.startFresh, "discard")])
    func passesTheMemoryCardDecisionOn(decision: MemoryCardDecision, expected: String) async throws {
        let (repository, host) = makeRepository(202, #"{"platform":"ps2","container":"a","claimed_at":"b"}"#)
        _ = try await repository.claim(romId: 7, memoryCard: decision)
        let request = try #require(URLProtocolStubRegistry.shared.recordedRequest(forHost: host))
        #expect(request.jsonBody?["card_import"] as? String == expected)
    }

    @Test(arguments: [
        (403, #"{"detail":"Insufficient permissions"}"#, StreamingError.notAllowed),
        (404, #"{"detail":"No streaming container"}"#, .notStreamable),
        (409, #"{"detail":{"message":"In use","draining":false,"rom_name":null,"claimed_at":null}}"#, .holderUnknown),
        (409, "not json", .busy),
        (409, #"{"detail":{"message":"Shutting down","draining":true}}"#, .savingPreviousGame),
        (428, #"{"detail":{"code":"memory_card_import_required","outcome":"unreadable","summary":null}}"#, .memoryCardFound(nil)),
        (428, """
        {"detail":{"code":"memory_card_import_required","outcome":"found",
        "summary":{"file_count":2,"total_bytes":1024,"game_codes":["ABCD"]}}}
        """, .memoryCardFound(FoundMemoryCard(fileCount: 2, totalBytes: 1024, gameCodes: ["ABCD"]))),
        (502, #"{"detail":"Could not prepare the memory card"}"#, .launchFailed),
        (404, "404 page not found", .unreachable),
        (502, "<html>Bad Gateway</html>", .unreachable),
        (504, "", .unreachable),
        (500, "Internal Server Error", .unreachable),
        (400, #"{"detail":"Not a disc of this rom"}"#, .launchFailed),
    ])
    func tellsWhyTheServerDeclined(statusCode: Int, body: String, expected: StreamingError) async {
        let (repository, _) = makeRepository(statusCode, body)
        await #expect(throws: expected) { try await repository.claim(romId: 7, memoryCard: nil) }
    }

    /// An earlier try can still have reserved, so this must not read like RomM's own refusal.
    @Test func aProxyTurningTheRequestAwayIsNoFailedLaunch() async {
        let (repository, _) = makeRepository(429, "")
        await #expect {
            try await repository.claim(romId: 7, memoryCard: nil)
        } throws: { error in
            if case APIClientError.invalidResponse(429, _) = error { true } else { false }
        }
    }

    /// The container serves several platforms, so the running game can be on another one.
    @Test(arguments: [#"{"status":"active"}"#, #"{"status":"active","host":"mailto:a"}"#])
    func findsThePlayersOwnRunningGame(status: String) async {
        let repository = makeBusyRepository(statuses: ["ngc": #"{"status":"ended"}"#, "ps2": status])
        let running = RunningStream(session: Self.ownSession, romName: "Game")
        await #expect(throws: StreamingError.alreadyPlaying(running)) { try await repository.claim(romId: 7, memoryCard: nil) }
    }

    @Test func anotherPlayersGameStaysBusy() async {
        let repository = makeBusyRepository(statuses: ["ngc": #"{"status":"ended"}"#, "ps2": #"{"status":"ended"}"#])
        await #expect(throws: StreamingError.busy) { try await repository.claim(romId: 7, memoryCard: nil) }
    }

    // MARK: - Running session

    @Test(arguments: [
        (#"{"status":"active","extraction_phase":"extracting","host":null}"#, StreamingSessionStatus.launching(isUnpacking: true)),
        (#"{"status":"active","extraction_phase":null,"host":null}"#, .launching(isUnpacking: false)),
        (#"{"status":"ended","termination":null}"#, .ended(reason: nil)),
        (#"{"status":"ended","termination":{"reason":"maintenance"}}"#, .ended(reason: "maintenance")),
        (#"{"status":"active","host":"https://play.example/streaming/?token=a%2Fb"}"#,
         .ready(StreamRoom(address: URL(string: "https://play.example/streaming/")!, token: StreamToken(value: "a/b")))),
        (#"{"status":"active","host":"https://play.example/?path=abc&token=t"}"#,
         .ready(StreamRoom(address: URL(string: "https://play.example/?path=abc")!, token: StreamToken(value: "t")))),
    ])
    func readsTheStatus(body: String, expected: StreamingSessionStatus) async throws {
        let (repository, _) = makeRepository(200, body)
        #expect(try await repository.status(of: Self.session) == expected)
    }

    @Test func resolvesARoomOnTheServersOwnAddress() async throws {
        let (repository, host) = makeRepository(200, #"{"status":"active","host":"/streaming/?token=t"}"#)
        let address = try #require(URL(string: "https://\(host)/streaming/"))
        #expect(try await repository.status(of: Self.session) == .ready(StreamRoom(address: address, token: StreamToken(value: "t"))))
    }

    @Test(arguments: ["https://play.example/?stream_token=t", "mailto:a"])
    func refusesAnAddressItCannotOpen(host: String) async {
        let (repository, _) = makeRepository(200, #"{"status":"active","host":"\#(host)"}"#)
        await #expect(throws: StreamingError.invalidRoomAddress) { try await repository.status(of: Self.session) }
    }

    @Test func neverPrintsTheToken() {
        let room = StreamRoom(address: URL(string: "https://play.example/")!, token: StreamToken(value: "secret"))
        var dumped = ""
        dump(room, to: &dumped)
        for text in ["\(room)", String(reflecting: StreamingSessionStatus.ready(room)), dumped] {
            #expect(!text.contains("secret"))
        }
    }

    @Test(arguments: [
        (200, #"{"status":"active"}"#, true), (200, #"{"status":"ended"}"#, false),
        (401, "", false), (403, "", false), (404, "", false),
    ])
    func heartbeatTellsWhetherTheSessionLives(statusCode: Int, body: String, expected: Bool) async throws {
        let (repository, host) = makeRepository(statusCode, body)
        #expect(try await repository.heartbeat(Self.session) == expected)
        let request = try #require(URLProtocolStubRegistry.shared.recordedRequest(forHost: host))
        #expect(request.queryItems.first { $0.name == "container" }?.value == "ps2/a b")
        #expect(request.queryItems.first { $0.name == "claimed_at" }?.value == Self.claimedAt)
    }

    @Test func aMissedHeartbeatDoesNotEndTheSession() async {
        let (repository, _) = makeRepository(503, "")
        await #expect(throws: APIClientError.self) { try await repository.heartbeat(Self.session) }
    }

    @Test func releaseNamesTheExactClaim() async throws {
        let (repository, host) = makeRepository(200, #"{"status":"released","platform":"ps2"}"#)

        try await repository.release(Self.session, saving: true)

        let request = try #require(URLProtocolStubRegistry.shared.recordedRequest(forHost: host))
        #expect(request.httpMethod == "DELETE")
        #expect(request.url.path == "/api/streaming/sessions/ps2")
        // A plus sign left as it is would reach the server as a space.
        #expect(request.url.query?.contains("%2B00:00") == true)
        #expect(request.queryItems.first { $0.name == "container" }?.value == "ps2/a b")
        #expect(request.queryItems.first { $0.name == "save" }?.value == "true")
    }

    /// Without the stamp an admin account could end another player's session.
    @Test func releaseAlwaysSendsTheStamp() async throws {
        let (repository, host) = makeRepository(200, #"{"status":"released","platform":"ps2"}"#)

        try await repository.release(Self.ownSession, saving: true)

        let request = try #require(URLProtocolStubRegistry.shared.recordedRequest(forHost: host))
        #expect(request.queryItems.first { $0.name == "claimed_at" }?.value == Self.claimedAt)
        #expect(!request.queryItems.contains { $0.name == "container" })
    }

    @Test func aSessionThatIsGoneCountsAsReleased() async throws {
        let (repository, _) = makeRepository(404, #"{"detail":"No container"}"#)
        try await repository.release(Self.session, saving: true)
    }

    /// Like a proxy's while RomM restarts.
    @Test func a404OfAProxySaysNothingAboutTheSession() async {
        let (repository, _) = makeRepository(404, "404 page not found")
        await #expect(throws: StreamingError.unreachable) { try await repository.release(Self.session, saving: true) }
        await #expect(throws: StreamingError.unreachable) { _ = try await repository.status(of: Self.session) }
        await #expect(throws: StreamingError.unreachable) { _ = try await repository.availability() }
    }

    @Test func aFailedReleaseIsReported() async {
        let (repository, _) = makeRepository(500, "")
        await #expect(throws: APIClientError.self) { try await repository.release(Self.session, saving: true) }
    }

    @Test func offlineRequestsFailInsteadOfWaiting() {
        let client = RommAPIClient(tokenProvider: SaveSyncStubTokenProvider(serverURL: ""), waitsForConnectivity: false)
        #expect(!client.urlSession.configuration.waitsForConnectivity)
    }

    // MARK: - Helpers

    private static func config(_ platforms: [String]) -> String {
        let containers = platforms.map {
            #"{"platform":"\#($0)","emulator":"e","supports_memory_cards":false,"supports_live_states":false}"#
        }
        return #"{"enabled":true,"containers":[\#(containers.joined(separator: ","))]}"#
    }

    private func makeBusyRepository(statuses: [String: String]) -> StreamingSessionRepository {
        let (repository, host) = makeRepository(409, """
        {"detail":{"message":"In use","draining":false,"rom_name":"Game","claimed_at":"\(Self.claimedAt)"}}
        """)
        func respond(_ path: String, _ body: String) {
            URLProtocolStubRegistry.shared.setResponse(
                StubbedResponse(statusCode: 200, body: Data(body.utf8)), forHost: host, path: "/api/streaming/" + path
            )
        }
        respond("config", Self.config(Array(statuses.keys)))
        for (platform, status) in statuses { respond("sessions/\(platform)/status", status) }
        return repository
    }

    private func makeRepository(
        _ statusCode: Int, _ body: String, serverVersion: String = "5.5.0"
    ) -> (StreamingSessionRepository, host: String) {
        let (client, host) = makeStubbedClient()
        URLProtocolStubRegistry.shared.setResponse(StubbedResponse(statusCode: statusCode, body: Data(body.utf8)), forHost: host)
        let heartbeat = FakeHeartbeatRepository()
        heartbeat.cachedVersion = serverVersion
        let repository = StreamingSessionRepository(
            apiClient: client, heartbeatRepository: heartbeat, serverURL: { "https://\(host)" }
        )
        return (repository, host)
    }
}
