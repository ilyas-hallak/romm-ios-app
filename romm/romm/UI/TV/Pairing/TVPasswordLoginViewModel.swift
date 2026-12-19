//
//  TVPasswordLoginViewModel.swift
//  romm
//
//  Fallback sign-in for Apple TV: username and password, reusing the same
//  classic-auth path the iPhone setup screen falls back to. Reached from the
//  pairing screen's "Other sign-in options", for servers or reviewers without
//  a second device to approve a pairing request on.
//

import Foundation
import Observation

@Observable
@MainActor
final class TVPasswordLoginViewModel {
    var serverURL: String
    var username = ""
    var password = ""
    private(set) var isSigningIn = false
    var errorMessage: String?

    /// Called once sign-in succeeds, so the pairing screen can switch to the library.
    var onSignedIn: () -> Void = {}

    private let saveSetupConfigurationUseCase: PSaveSetupConfigurationUseCase
    private let setupRepository: PSetupRepository
    private let heartbeatRepository: PHeartbeatRepository

    init(
        serverURL: String = "",
        saveSetupConfigurationUseCase: PSaveSetupConfigurationUseCase,
        setupRepository: PSetupRepository,
        heartbeatRepository: PHeartbeatRepository
    ) {
        self.serverURL = serverURL
        self.saveSetupConfigurationUseCase = saveSetupConfigurationUseCase
        self.setupRepository = setupRepository
        self.heartbeatRepository = heartbeatRepository
    }

    var canSignIn: Bool {
        !serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !username.isEmpty && !password.isEmpty && !isSigningIn
    }

    func signIn() async {
        guard canSignIn else { return }
        serverURL = ServerURLNormalizer.normalize(serverURL)
        isSigningIn = true
        errorMessage = nil

        let capabilities = await heartbeatRepository.detectAuthCapabilities(serverURL: serverURL)
        if let message = TVServerCapabilityMessage.blockingMessage(for: capabilities, method: .classic) {
            errorMessage = message
            isSigningIn = false
            return
        }

        do {
            // Server versions outside the supported range don't get a warning
            // screen on tvOS yet, so let the login through rather than
            // blocking on a check the user has no way to acknowledge.
            _ = try await saveSetupConfigurationUseCase.execute(
                serverURL: serverURL,
                username: username,
                password: password,
                allowIncompatibleVersionLogin: true
            )
            try setupRepository.saveAuthMethod(.classic)
            onSignedIn()
        } catch {
            errorMessage = error.localizedDescription
        }
        isSigningIn = false
    }
}
