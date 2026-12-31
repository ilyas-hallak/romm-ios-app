import Foundation

final class StreamingSessionRepository: PStreamingSessionRepository {
    private static let minimumServerVersion = "5.5.0"
    /// The server waits up to 120 seconds for the container before it answers a
    /// claim. Giving up earlier would leave a session nobody knows about.
    private static let claimTimeout: TimeInterval = 150

    private let apiClient: PRommAPIClient
    private let claimClient: PRommAPIClient
    private let heartbeatRepository: PHeartbeatRepository
    private let serverURL: () -> String?

    /// - Parameter claimClient: Sends the claims, which take longer than the rest.
    init(
        apiClient: PRommAPIClient, claimClient: PRommAPIClient? = nil,
        heartbeatRepository: PHeartbeatRepository, serverURL: @escaping () -> String?
    ) {
        self.apiClient = apiClient
        self.claimClient = claimClient ?? apiClient
        self.heartbeatRepository = heartbeatRepository
        self.serverURL = serverURL
    }

    /// With a client of its own, because giving up a session offline has to
    /// fail in time instead of waiting for the network.
    convenience init(tokenProvider: PTokenProvider, heartbeatRepository: PHeartbeatRepository) {
        self.init(
            apiClient: RommAPIClient(tokenProvider: tokenProvider, waitsForConnectivity: false),
            claimClient: RommAPIClient(
                tokenProvider: tokenProvider, waitsForConnectivity: false, requestTimeout: Self.claimTimeout
            ),
            heartbeatRepository: heartbeatRepository,
            serverURL: { tokenProvider.getServerURL() }
        )
    }

    func availability() async throws -> StreamingAvailability {
        guard try await isServerNewEnough() else { return .unavailable }
        do {
            let config = try await apiClient.get("api/streaming/config", responseType: StreamingConfigSchema.self)
            guard config.enabled else { return .unavailable }
            let platforms = config.containers.map { container in
                (container.platform, StreamingAvailability.Platform(
                    emulator: container.emulator,
                    supportsMemoryCards: container.supports_memory_cards,
                    supportsLiveStates: container.supports_live_states
                ))
            }
            return StreamingAvailability(platforms: Dictionary(platforms) { first, _ in first })
        } catch APIClientError.invalidResponse(404, let body) where Self.detail(String.self, in: body) == nil {
            throw StreamingError.unreachable
        } catch APIClientError.invalidResponse(403, _), APIClientError.invalidResponse(404, _) {
            return .unavailable
        }
    }

    func claim(romId: Int, memoryCard: MemoryCardDecision?) async throws -> StreamingSession {
        do {
            let claim = try await claimClient.post(
                "api/streaming/sessions",
                body: StreamingClaimRequest(rom_id: romId, card_import: memoryCard.map(Self.answer)),
                responseType: StreamingClaimSchema.self
            )
            return StreamingSession(platform: claim.platform, container: claim.container, claimedAt: claim.claimed_at)
        } catch APIClientError.conflict(let body) {
            throw await busyError(from: body)
        } catch APIClientError.invalidResponse(let code, let body) {
            throw Self.claimError(code: code, body: body)
        }
    }

    func status(of session: StreamingSession) async throws -> StreamingSessionStatus {
        // Decoded here, because the API client logs an answer it cannot read
        // and this one holds the token.
        let data = try await Self.withoutForeign404 {
            try await apiClient.get(Self.path(session, "/status", query: ["claimed_at": session.claimedAt]))
        }
        let status = try JSONDecoder().decode(StreamingStatusSchema.self, from: data)
        guard status.status == "active" else { return .ended(reason: status.termination?.reason) }
        guard let host = status.host else { return .launching(isUnpacking: status.extraction_phase != nil) }
        guard let room = room(host) else { throw StreamingError.invalidRoomAddress }
        return .ready(room)
    }

    func heartbeat(_ session: StreamingSession) async throws -> Bool {
        do {
            let data = try await apiClient.post(Self.path(session, "/heartbeat", query: Self.claimQuery(session)), body: nil)
            return try JSONDecoder().decode(StreamingStatusSchema.self, from: data).status == "active"
        } catch APIClientError.authenticationRequired,
                APIClientError.invalidResponse(403, _), APIClientError.invalidResponse(404, _) {
            return false
        }
    }

    func release(_ session: StreamingSession, saving: Bool) async throws {
        var query = Self.claimQuery(session)
        query["save"] = saving ? "true" : "false"
        do {
            _ = try await Self.withoutForeign404 { try await apiClient.delete(Self.path(session, "", query: query)) }
        } catch APIClientError.invalidResponse(404, _) {
            // Nothing left to release.
        }
    }

    func isServerReachable() async -> Bool { await apiClient.isServerReachable() }

    private func isServerNewEnough() async throws -> Bool {
        let version: String
        if let known = heartbeatRepository.getLastKnownServerVersion() {
            version = known
        } else {
            version = try await heartbeatRepository.getHeartbeat().version
        }
        return ServerVersion.compare(version, Self.minimumServerVersion) >= 0
    }

    /// A container proxied onto RomM's own origin is reported as a bare path.
    private func room(_ host: String) -> StreamRoom? {
        guard let url = URL(string: host, relativeTo: serverURL().flatMap(URL.init)),
              var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
        let query = components.queryItems ?? []
        // Older containers use this one and no protocol the app speaks.
        guard !query.contains(where: { $0.name == "stream_token" }) else { return nil }
        let token = query.first { $0.name == "token" }?.value
        let rest = query.filter { $0.name != "token" }
        components.queryItems = rest.isEmpty ? nil : rest
        components.fragment = nil
        guard components.host != nil, let address = components.url else { return nil }
        return StreamRoom(address: address, token: token.map(StreamToken.init))
    }

    private static func answer(_ decision: MemoryCardDecision) -> String {
        switch decision {
        case .keep: "adopt"
        case .startFresh: "discard"
        }
    }

    private static func claimQuery(_ session: StreamingSession) -> [String: String] {
        var query = ["claimed_at": session.claimedAt]
        query["container"] = session.container
        return query
    }

    private static func path(_ session: StreamingSession, _ suffix: String, query: [String: String]) -> String {
        let query = query.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingURLFormValueEncoding())" }
            .joined(separator: "&")
        return "api/streaming/sessions/\(session.platform)\(suffix)?\(query)"
    }

    // MARK: - Declined starts

    private static func claimError(code: Int, body: String) -> Error {
        let isFromRomM = detail(String.self, in: body) != nil
        switch code {
        case 403: return StreamingError.notAllowed
        case 404: return isFromRomM ? StreamingError.notStreamable : StreamingError.unreachable
        case 428:
            let summary = detail(StreamingMemoryCardSchema.self, in: body)?.summary
            return StreamingError.memoryCardFound(summary.map {
                FoundMemoryCard(fileCount: $0.file_count, totalBytes: $0.total_bytes, gameCodes: $0.game_codes)
            })
        // RomM explains its own errors, and frees the container before it does.
        case _ where isFromRomM: return StreamingError.launchFailed
        // A proxy in between, or a crash, a session may have been reserved all the same.
        case 408, 500...: return StreamingError.unreachable
        // Turned away before RomM saw it, which says nothing about an earlier try.
        default: return APIClientError.invalidResponse(code, body)
        }
    }

    /// A proxy answers 404 while RomM restarts. Only RomM's own says that
    /// something is gone.
    private static func withoutForeign404(_ request: () async throws -> Data) async throws -> Data {
        do {
            return try await request()
        } catch APIClientError.invalidResponse(404, let body) where detail(String.self, in: body) == nil {
            throw StreamingError.unreachable
        }
    }

    private func busyError(from body: String) async -> StreamingError {
        guard let busy = Self.detail(StreamingBusySchema.self, in: body) else { return .busy }
        if busy.draining == true { return .savingPreviousGame }
        // Also the answer while an earlier try of the same player still reserves.
        guard let claimedAt = busy.claimed_at else { return .holderUnknown }
        do {
            guard let session = try await ownSession(claimedAt: claimedAt) else { return .busy }
            return .alreadyPlaying(RunningStream(session: session, romName: busy.rom_name))
        } catch {
            return .holderUnknown
        }
    }

    /// The server does not say who holds the container, but it only reports a
    /// session as active to its owner. One container serves several platforms,
    /// so the running game can belong to any of them.
    private func ownSession(claimedAt: String) async throws -> StreamingSession? {
        var failure: Error?
        for platform in try await availability().platformSlugs {
            let session = StreamingSession(platform: platform, container: nil, claimedAt: claimedAt)
            do {
                if try await isActive(session) { return session }
            } catch APIClientError.networkError(let error) {
                // Each of the others could take just as long to fail.
                throw APIClientError.networkError(error)
            } catch {
                failure = error
            }
        }
        if let failure { throw failure }
        return nil
    }

    private func isActive(_ session: StreamingSession) async throws -> Bool {
        do {
            if case .ended = try await status(of: session) { return false }
            return true
        } catch StreamingError.invalidRoomAddress {
            // Only an active session has an address.
            return true
        } catch APIClientError.invalidResponse(404, _) {
            return false
        }
    }

    private static func detail<Detail: Codable>(_ type: Detail.Type, in body: String) -> Detail? {
        try? JSONDecoder().decode(StreamingErrorSchema<Detail>.self, from: Data(body.utf8)).detail
    }
}
