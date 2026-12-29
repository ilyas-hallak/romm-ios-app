//
//  TVPairingViewModel.swift
//  romm
//
//  Drives the Apple TV pairing screen: the user types a server address, the
//  TV shows a code and a QR of the approval page, and polls until a phone or
//  computer approves it. No password ever reaches the TV.
//

import Foundation
import Observation

enum TVPairingPhase: Equatable {
    case enteringServerURL
    case starting
    case waitingForApproval(userCode: String, verificationURL: String)
    case failed(message: String)
    case paired
    /// Username/password fallback, shown via "Other sign-in options".
    case classicLogin
}

@Observable
@MainActor
final class TVPairingViewModel {
    var serverURL = "" {
        didSet {
            if oldValue != serverURL { isSharedServerURL = false }
        }
    }
    private(set) var phase: TVPairingPhase = .enteringServerURL
    /// Whether `serverURL` came from the iPhone's shared iCloud item, rather
    /// than being typed in on the TV.
    private(set) var isSharedServerURL = false

    /// Called once the token is stored, so the root view can switch to the library.
    var onPaired: () -> Void = {}

    /// Username/password fallback, reached via "Other sign-in options".
    let passwordLoginViewModel: TVPasswordLoginViewModel

    private let deviceAuthService: PDeviceAuthService
    private let setupRepository: PSetupRepository
    private let heartbeatRepository: PHeartbeatRepository
    private let sharedSignInRepository: PSharedSignInRepository
    private let clientTokenService: ClientTokenAuthService
    private var pollTask: Task<Void, Never>?
    /// Set by "Use Another Server" so a later re-check (foreground, focus)
    /// doesn't immediately re-offer the same address the user just declined.
    private var declinedSharedServerURL: String?
    private var sharedSignInObserver: NSObjectProtocol?

    init(
        deviceAuthService: PDeviceAuthService,
        setupRepository: PSetupRepository,
        heartbeatRepository: PHeartbeatRepository,
        saveSetupConfigurationUseCase: PSaveSetupConfigurationUseCase,
        sharedSignInRepository: PSharedSignInRepository? = nil,
        clientTokenService: ClientTokenAuthService? = nil
    ) {
        self.deviceAuthService = deviceAuthService
        self.setupRepository = setupRepository
        self.heartbeatRepository = heartbeatRepository
        self.sharedSignInRepository = sharedSignInRepository ?? SharedSignInRepository()
        self.clientTokenService = clientTokenService ?? ClientTokenAuthService()
        self.passwordLoginViewModel = TVPasswordLoginViewModel(
            saveSetupConfigurationUseCase: saveSetupConfigurationUseCase,
            setupRepository: setupRepository,
            heartbeatRepository: heartbeatRepository
        )

        // The value can arrive after launch, since iCloud delivers it
        // asynchronously rather than on a fixed schedule.
        sharedSignInObserver = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkSharedSignIn() }
        }

        passwordLoginViewModel.onSignedIn = { [weak self] in
            guard let self else { return }
            self.phase = .paired
            self.onPaired()
        }
    }

    deinit {
        // Block based observers are not removed automatically.
        MainActor.assumeIsolated {
            if let sharedSignInObserver {
                NotificationCenter.default.removeObserver(sharedSignInObserver)
            }
        }
    }

    /// Re-checks the iCloud-shared server URL and starts pairing with it right
    /// away. Called on first appearance and whenever the pairing screen
    /// becomes visible again, since iCloud sync from the iPhone can lag.
    func checkSharedSignIn() {
        guard case .enteringServerURL = phase else { return }
        guard let url = sharedSignInRepository.getServerURL(), !url.isEmpty else { return }
        guard url != declinedSharedServerURL else { return }
        serverURL = url
        isSharedServerURL = true
        Task { await startPairing() }
    }

    var canStartPairing: Bool {
        !serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isBusy
    }

    var isBusy: Bool {
        switch phase {
        case .starting, .waitingForApproval: return true
        case .enteringServerURL, .failed, .paired, .classicLogin: return false
        }
    }

    func startPairing() async {
        guard canStartPairing else { return }
        serverURL = ServerURLNormalizer.normalize(serverURL)
        phase = .starting

        // A heartbeat first, so an old server or one with pairing unsupported
        // gets a clear message instead of a raw HTTP error from the pairing
        // endpoint itself.
        let capabilities = await heartbeatRepository.detectAuthCapabilities(serverURL: serverURL)
        if let message = TVServerCapabilityMessage.blockingMessage(for: capabilities, method: .deviceFlow) {
            phase = .failed(message: message)
            return
        }

        do {
            let info = try await deviceAuthService.initPairing(
                serverURL: serverURL,
                scopes: DeviceAuthService.defaultScopes
            )
            guard let verificationURL = deviceAuthService.verificationURL(serverURL: serverURL, init: info) else {
                phase = .failed(message: "The server returned an invalid pairing link.")
                return
            }
            phase = .waitingForApproval(userCode: info.userCode, verificationURL: verificationURL.absoluteString)
            pollTask = Task { [weak self] in
                await self?.poll(info: info)
            }
        } catch {
            phase = .failed(message: error.localizedDescription)
        }
    }

    /// Shows the username/password fallback, seeded with whatever address is
    /// already typed in. Ends a pairing that is still waiting for approval.
    func showOtherOptions() {
        stopPolling()
        passwordLoginViewModel.serverURL = serverURL
        passwordLoginViewModel.errorMessage = nil
        phase = .classicLogin
    }

    func dismissOtherOptions() {
        phase = .enteringServerURL
    }

    private func poll(info: DeviceAuthInitResponse) async {
        do {
            let token = try await deviceAuthService.pollForToken(serverURL: serverURL, init: info)
            // An approval that lands just as the user leaves must not sign them in.
            guard !Task.isCancelled else { return }
            try persist(token: token)
            phase = .paired
            onPaired()
        } catch DeviceAuthError.cancelled {
            // The user backed out, the phase has already moved on.
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(message: error.localizedDescription)
        }
    }

    /// Stops polling and goes back to the address field. Keeps it filled in,
    /// unless the address came from the iPhone's shared sign-in ("use another
    /// server"), in which case it's cleared for a fresh address.
    func cancelPairing() {
        stopPolling()
        if isSharedServerURL {
            declinedSharedServerURL = serverURL
            serverURL = ""
        }
        isSharedServerURL = false
        phase = .enteringServerURL
    }

    func retry() {
        phase = .enteringServerURL
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    /// Stores the token exactly as the iPhone app's browser sign-in does: as a
    /// bound client token (`AuthMethod.clientToken`), since that is what the
    /// server actually handed back.
    private func persist(token: DeviceAuthTokenResponse) throws {
        let info = ClientTokenInfo(
            tokenId: 0,
            name: "Apple TV",
            scopes: token.scopes,
            expiresAt: Self.parseISODate(token.expiresAt)
        )
        try clientTokenService.saveToken(token.accessToken, info: info)
        UserDefaults.standard.set(token.deviceId, forKey: "sync.deviceId")
        try setupRepository.saveClientTokenSetup(
            serverURL: serverURL,
            tokenName: info.name,
            version: "unknown",
            allowIncompatibleVersionLogin: false
        )
    }

    private static func parseISODate(_ string: String?) -> Date? {
        guard let string else { return nil }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }
}
