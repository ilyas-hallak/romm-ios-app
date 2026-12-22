import Foundation

final class PlaySessionRepository: PPlaySessionRepository {
    private let apiClient: PRommAPIClient

    init(apiClient: PRommAPIClient) {
        self.apiClient = apiClient
    }

    func isServerReachable() async -> Bool {
        await apiClient.isServerReachable()
    }

    func currentUserId() async throws -> Int {
        try await apiClient.getCurrentUser().id
    }

    func isDeviceKnown(id: String) async throws -> Bool {
        do {
            _ = try await apiClient.getDevice(id: id)
            return true
        } catch APIClientError.invalidResponse(404, _) {
            return false
        } catch APIClientError.invalidResponse(403, _) {
            // This sign-in may not read devices, so there is nothing to check.
            return true
        }
    }

    func submit(_ sessions: [PlaySession], deviceId: String) async throws -> [PlaySessionSubmitResult?] {
        let response = try await apiClient.submitPlaySessions(
            PlaySessionIngestRequest(deviceId: deviceId, sessions: sessions.map(PlaySessionEntry.init))
        )
        // The server lists rejected sessions first, only the index is reliable.
        var results = [PlaySessionSubmitResult?](repeating: nil, count: sessions.count)
        for result in response.results where results.indices.contains(result.index) {
            switch result.status {
            case "created", "duplicate": results[result.index] = .stored
            case "error": results[result.index] = .rejected
            default: break
            }
        }
        return results
    }
}
