//
//  TVSessionStore.swift
//  romm
//
//  Whether this Apple TV is paired with a server, checked the same way
//  `AppViewModel.checkInitialState()` does on the iPhone: a saved
//  configuration plus a usable token, whether that came from pairing (a
//  bound client token) or the username/password fallback (an OAuth2 token
//  stored on the configuration itself).
//

import Foundation
import Observation

@Observable
@MainActor
final class TVSessionStore {
    private(set) var isPaired: Bool

    private let setupRepository: PSetupRepository
    private let configurationService: ConfigurationService
    private let clientTokenService: ClientTokenAuthService
    private let downloadQueueManager: PDownloadCancelling

    init(
        setupRepository: PSetupRepository,
        configurationService: ConfigurationService? = nil,
        clientTokenService: ClientTokenAuthService? = nil,
        downloadQueueManager: PDownloadCancelling
    ) {
        let clientTokenService = clientTokenService ?? ClientTokenAuthService()
        self.setupRepository = setupRepository
        self.configurationService = configurationService ?? DefaultConfigurationService.shared
        self.clientTokenService = clientTokenService
        self.downloadQueueManager = downloadQueueManager
        self.isPaired = Self.hasUsableSession(
            setupRepository: setupRepository,
            clientTokenService: clientTokenService
        )
    }

    func refresh() {
        isPaired = Self.hasUsableSession(
            setupRepository: setupRepository,
            clientTokenService: clientTokenService
        )
    }

    func logOut() {
        downloadQueueManager.cancelAll()
        // The setup repository only drops a paired token. Server, user name and
        // password sit in the configuration and would sign the next launch in.
        try? configurationService.clearConfiguration()
        try? setupRepository.clearSetupConfiguration()
        clientTokenService.clearToken()
        isPaired = false
    }

    private static func hasUsableSession(
        setupRepository: PSetupRepository,
        clientTokenService: ClientTokenAuthService
    ) -> Bool {
        guard let configuration = setupRepository.getSetupConfiguration() else { return false }
        switch setupRepository.getAuthMethod() {
        case .clientToken:
            return clientTokenService.getToken() != nil
        case .classic:
            return configuration.token != nil
        case .deviceFlow:
            return false
        }
    }
}
