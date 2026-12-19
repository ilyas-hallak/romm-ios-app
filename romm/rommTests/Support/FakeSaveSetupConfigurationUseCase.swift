import Foundation
@testable import romm

/// Shared stand-in for `PSaveSetupConfigurationUseCase`, so tests can script
/// a classic login's outcome without a real server.
final class FakeSaveSetupConfigurationUseCase: PSaveSetupConfigurationUseCase, @unchecked Sendable {
    private(set) var lastServerURL: String?
    private(set) var lastUsername: String?
    private(set) var lastPassword: String?
    private(set) var callCount = 0
    var result: Result<SetupConfiguration, Error> = .success(
        SetupConfiguration(
            serverURL: "https://romm.example.com",
            username: "ilyas",
            password: "secret",
            token: "token-123",
            refreshToken: nil,
            setupDate: Date(),
            version: "5.2.0"
        )
    )

    func execute(
        serverURL: String,
        username: String,
        password: String,
        allowIncompatibleVersionLogin: Bool
    ) async throws -> SetupConfiguration {
        lastServerURL = serverURL
        lastUsername = username
        lastPassword = password
        callCount += 1
        return try result.get()
    }
}
