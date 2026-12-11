//
//  TVSessionStore.swift
//  romm
//
//  Whether this Apple TV is paired with a server, checked the same way
//  `AppViewModel.checkInitialState()` does on the iPhone: a saved
//  configuration plus a usable token.
//

import Foundation
import Observation

@Observable
@MainActor
final class TVSessionStore {
    private(set) var isPaired: Bool

    private let setupRepository: PSetupRepository
    private let clientTokenService: ClientTokenAuthService
    private let downloadQueueManager: PDownloadCancelling

    init(
        setupRepository: PSetupRepository,
        clientTokenService: ClientTokenAuthService? = nil,
        downloadQueueManager: PDownloadCancelling
    ) {
        let clientTokenService = clientTokenService ?? ClientTokenAuthService()
        self.setupRepository = setupRepository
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
        try? setupRepository.clearSetupConfiguration()
        clientTokenService.clearToken()
        isPaired = false
    }

    private static func hasUsableSession(
        setupRepository: PSetupRepository,
        clientTokenService: ClientTokenAuthService
    ) -> Bool {
        guard setupRepository.getSetupConfiguration() != nil else { return false }
        return setupRepository.getAuthMethod() == .clientToken && clientTokenService.getToken() != nil
    }
}
