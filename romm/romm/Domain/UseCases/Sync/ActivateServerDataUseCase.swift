import Foundation

/// Asked when an address is new and nothing tells whether the server is, too.
struct SameServerQuestion: Identifiable, Equatable {
    let serverId: String
    let previousURL: String

    var id: String { serverId }
}

enum ServerDataActivation: Equatable {
    /// `isSwitch` when a different server was signed in before.
    case activated(isSwitch: Bool)
    case needsAnswer(SameServerQuestion)
}

protocol PActivateServerDataUseCase {
    /// Finds out which server the app is signed in to and switches the local
    /// data over to it.
    func execute() async -> ServerDataActivation
    /// Settles a `SameServerQuestion`, `nil` stands for a different server.
    func execute(answer serverId: String?)
}

final class ActivateServerDataUseCase: PActivateServerDataUseCase {
    private enum Recognition {
        case known
        case unknown
        case unclear
    }

    private let setupRepository: PSetupRepository
    private let apiClient: PRommAPIClient
    private let serverData: PServerDataRepository
    private let downloads: PDownloadCancelling

    init(
        setupRepository: PSetupRepository,
        apiClient: PRommAPIClient,
        serverData: PServerDataRepository,
        downloads: PDownloadCancelling
    ) {
        self.setupRepository = setupRepository
        self.apiClient = apiClient
        self.serverData = serverData
        self.downloads = downloads
    }

    func execute() async -> ServerDataActivation {
        let urls = currentURLs
        guard !urls.isEmpty else { return .activated(isSwitch: false) }
        if let known = serverData.knownServer(matching: urls) {
            return .activated(isSwitch: activate(known.id, urls: urls))
        }

        var unclear: KnownServer?
        for server in serverData.knownServers() {
            switch await recognize(server) {
            case .known: return .activated(isSwitch: activate(server.id, urls: urls))
            case .unknown: continue
            case .unclear: unclear = unclear ?? server
            }
        }
        if let unclear, let previousURL = unclear.urls.first {
            return .needsAnswer(SameServerQuestion(serverId: unclear.id, previousURL: previousURL))
        }
        return .activated(isSwitch: activate(nil, urls: urls))
    }

    func execute(answer serverId: String?) {
        activate(serverId, urls: currentURLs)
    }

    /// A download still running for the old server would be filed under the
    /// new one, so it has to stop first.
    @discardableResult
    private func activate(_ serverId: String?, urls: [String]) -> Bool {
        let previous = serverData.knownServers().first
        let isSwitch = previous != nil && previous?.id != serverId
        if isSwitch {
            downloads.cancelAll()
            downloads.clearCompleted()
        }
        serverData.activate(serverId: serverId, urls: urls)
        return isSwitch
    }

    private var currentURLs: [String] {
        guard let config = setupRepository.getSetupConfiguration() else { return [] }
        return [config.serverURL, config.alternativeServerURL].compactMap { $0 }
    }

    /// Only the server that registered this device knows its id.
    private func recognize(_ server: KnownServer) async -> Recognition {
        guard let deviceId = server.deviceId else { return .unclear }
        do {
            return try await apiClient.getDevice(id: deviceId).id == deviceId ? .known : .unclear
        } catch APIClientError.invalidResponse(404, _) {
            return .unknown
        } catch {
            return .unclear
        }
    }
}
