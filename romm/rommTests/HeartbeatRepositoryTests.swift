//
//  HeartbeatRepositoryTests.swift
//  rommTests
//

import Testing
import Foundation
@testable import romm

@MainActor
struct HeartbeatRepositoryTests {

    // MARK: - isVersionCompatible: development builds

    @Test func developmentVersionIsNotCompatible() {
        let repo = HeartbeatRepository(apiClient: FakeAPIClient())
        // "development" > maxSupportedServerVersion → belowMax-Check schlägt fehl
        #expect(repo.isVersionCompatible("development") == false)
    }

    // MARK: - isVersionCompatible: normale Releases

    // Derived from the repository's own bounds rather than hard coded: the
    // supported range moves with every server release these tests should survive.
    @Test func minSupportedVersionIsCompatible() {
        let repo = HeartbeatRepository(apiClient: FakeAPIClient())
        #expect(repo.isVersionCompatible(repo.minSupportedServerVersion) == true)
    }

    @Test func maxSupportedVersionIsCompatible() {
        let repo = HeartbeatRepository(apiClient: FakeAPIClient())
        #expect(repo.isVersionCompatible(repo.maxSupportedServerVersion) == true)
    }

    @Test func versionBelowMinIsNotCompatible() {
        let repo = HeartbeatRepository(apiClient: FakeAPIClient())
        #expect(repo.isVersionCompatible("4.0.9") == false)
    }

    @Test func versionAboveMaxIsNotCompatible() {
        let repo = HeartbeatRepository(apiClient: FakeAPIClient())
        #expect(repo.isVersionCompatible("99.0.0") == false)
    }

    @Test func prereleaseVersionStripsCorrectly() {
        let repo = HeartbeatRepository(apiClient: FakeAPIClient())
        // "4.8.0-alpha.1" → "4.8.0" → kompatibel
        #expect(repo.isVersionCompatible("4.8.0-alpha.1") == true)
    }

    @Test func laterPatchOfMaxMinorIsCompatible() {
        let repo = HeartbeatRepository(apiClient: FakeAPIClient())
        let (major, minor) = Self.majorMinor(of: repo.maxSupportedServerVersion)
        #expect(repo.isVersionCompatible("\(major).\(minor).0") == true)
        #expect(repo.isVersionCompatible("\(major).\(minor).1") == true)
        #expect(repo.isVersionCompatible("\(major).\(minor).9") == true)
        #expect(repo.isVersionCompatible("\(major).\(minor).0-beta") == true)
        #expect(repo.isVersionCompatible("\(major).\(minor).5-rc.1") == true)
    }

    @Test func plain540IsCompatible() {
        // The exact report: a server on 5.4.0 showed up as "outside the
        // supported range" even though maxSupportedServerVersion is 5.4.1.
        let repo = HeartbeatRepository(apiClient: FakeAPIClient())
        #expect(repo.isVersionCompatible("5.4.0") == true)
    }

    // MARK: - checkServerVersion: a changed server version

    private static func repo(serverVersion: String, lastKnown: String) -> HeartbeatRepository {
        let defaults = UserDefaults(suiteName: "HeartbeatRepositoryTests-\(UUID().uuidString)")!
        let apiClient = FakeAPIClient()
        apiClient.heartbeatToReturn = HeartbeatResponse(
            SYSTEM: SystemDict(VERSION: serverVersion),
            METADATA_SOURCES: MetadataSourcesDict(),
            FILESYSTEM: FilesystemDict(),
            EMULATION: EmulationDict(),
            FRONTEND: FrontendDict(),
            OIDC: OIDCDict()
        )
        let repo = HeartbeatRepository(apiClient: apiClient, userDefaults: defaults)
        repo.saveServerVersion(lastKnown)
        return repo
    }

    /// The report: updating the server to a supported release still asked
    /// "Server Version Changed" on every device.
    @Test func updateToASupportedVersionIsStoredWithoutAWarning() async throws {
        let repo = Self.repo(serverVersion: "5.5.2", lastKnown: "5.4.0")

        let heartbeat = try await repo.checkServerVersion(allowIncompatibleVersion: false)

        #expect(heartbeat.version == "5.5.2")
        #expect(repo.getLastKnownServerVersion() == "5.5.2")
    }

    @Test func updateToASupportedVersionPassesTheFullCheckToo() async throws {
        let repo = Self.repo(serverVersion: "5.5.2", lastKnown: "5.4.0")

        _ = try await repo.checkServerVersion()

        #expect(repo.getLastKnownServerVersion() == "5.5.2")
    }

    @Test func updateToAnUnsupportedVersionStillAsks() async throws {
        let repo = Self.repo(serverVersion: "9.0.0", lastKnown: "5.4.0")

        await #expect(throws: HeartbeatError.self) {
            try await repo.checkServerVersion(allowIncompatibleVersion: true)
        }
        #expect(repo.getLastKnownServerVersion() == "5.4.0")
    }

    @Test func nextMinorAboveMaxIsNotCompatible() {
        let repo = HeartbeatRepository(apiClient: FakeAPIClient())
        let (major, minor) = Self.majorMinor(of: repo.maxSupportedServerVersion)
        #expect(repo.isVersionCompatible("\(major).\(minor + 1).0") == false)
    }

    private static func majorMinor(of version: String) -> (Int, Int) {
        let parts = version.split(separator: ".").compactMap { Int($0) }
        return (parts[0], parts[1])
    }
}

@MainActor
struct ConnectionLogFormatterTests {

    @Test func formattedLogContainsAppVersionHeader() {
        let entries: [ConnectionLogEntry] = [
            ConnectionLogEntry(message: "Checking URL", type: .info),
            ConnectionLogEntry(message: "Connection refused", type: .error, details: "ECONNREFUSED"),
        ]
        let result = ConnectionDebugPanel.formatLogsForClipboard(entries, appVersion: "1.2.3")
        #expect(result.hasPrefix("RomM iOS v1.2.3\n\n"))
    }

    @Test func formattedLogContainsEachEntryMessage() {
        let entries: [ConnectionLogEntry] = [
            ConnectionLogEntry(message: "Checking URL", type: .info),
            ConnectionLogEntry(message: "Connection refused", type: .error, details: "ECONNREFUSED"),
        ]
        let result = ConnectionDebugPanel.formatLogsForClipboard(entries, appVersion: "1.0.0")
        #expect(result.contains("Checking URL"))
        #expect(result.contains("Connection refused"))
        #expect(result.contains("ECONNREFUSED"))
    }

    @Test func formattedLogIncludesTimestamp() {
        let entries: [ConnectionLogEntry] = [
            ConnectionLogEntry(message: "Test", type: .info),
        ]
        let result = ConnectionDebugPanel.formatLogsForClipboard(entries, appVersion: "1.0.0")
        // Timestamp format HH:mm:ss — matches digits:digits:digits
        let hasTimestamp = result.range(of: #"\d{2}:\d{2}:\d{2}"#, options: .regularExpression) != nil
        #expect(hasTimestamp)
    }

    @Test func formattedLogContainsCorrectTypeLabels() {
        let entries: [ConnectionLogEntry] = [
            ConnectionLogEntry(message: "A", type: .info),
            ConnectionLogEntry(message: "B", type: .success),
            ConnectionLogEntry(message: "C", type: .warning),
            ConnectionLogEntry(message: "D", type: .error),
        ]
        let result = ConnectionDebugPanel.formatLogsForClipboard(entries, appVersion: "1.0.0")
        #expect(result.contains("[info]"))
        #expect(result.contains("[ok]"))
        #expect(result.contains("[warn]"))
        #expect(result.contains("[error]"))
    }
}
