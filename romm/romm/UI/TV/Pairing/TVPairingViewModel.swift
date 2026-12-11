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
}

@Observable
@MainActor
final class TVPairingViewModel {
    var serverURL = ""
    private(set) var phase: TVPairingPhase = .enteringServerURL

    /// Called once the token is stored, so the root view can switch to the library.
    var onPaired: () -> Void = {}

    private let deviceAuthService: PDeviceAuthService
    private let setupRepository: PSetupRepository
    private let clientTokenService: ClientTokenAuthService
    private var pollTask: Task<Void, Never>?

    init(
        deviceAuthService: PDeviceAuthService,
        setupRepository: PSetupRepository,
        clientTokenService: ClientTokenAuthService = ClientTokenAuthService()
    ) {
        self.deviceAuthService = deviceAuthService
        self.setupRepository = setupRepository
        self.clientTokenService = clientTokenService
    }

    var canStartPairing: Bool {
        !serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isBusy
    }

    var isBusy: Bool {
        switch phase {
        case .starting, .waitingForApproval: return true
        case .enteringServerURL, .failed, .paired: return false
        }
    }

    func startPairing() async {
        guard canStartPairing else { return }
        phase = .starting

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

    private func poll(info: DeviceAuthInitResponse) async {
        do {
            let token = try await deviceAuthService.pollForToken(serverURL: serverURL, init: info)
            try persist(token: token)
            phase = .paired
            onPaired()
        } catch DeviceAuthError.cancelled {
            // The user backed out, `cancelPairing` already reset the phase.
        } catch {
            phase = .failed(message: error.localizedDescription)
        }
    }

    /// Stops polling and goes back to the address field, keeping it filled in.
    func cancelPairing() {
        pollTask?.cancel()
        pollTask = nil
        phase = .enteringServerURL
    }

    func retry() {
        phase = .enteringServerURL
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
