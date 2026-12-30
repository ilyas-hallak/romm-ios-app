//
//  SyncDeviceRepository.swift
//  romm
//
//  Registers this app instance as a RomM sync device once and persists its id.
//

import Foundation
import UIKit

final class SyncDeviceRepository: PSyncDeviceRepository {
    private let logger = Logger.sync
    private let apiClient: PRommAPIClient
    private let userDefaults: UserDefaults
    private let heartbeat: PHeartbeatRepository
    private let serverData: PServerDataRepository?

    /// The device + sync negotiate routers are available from RomM 4.9.0.
    private let minSyncVersion = "4.9.0"
    /// The channels + snapshots routers are available from RomM 5.5.0.
    private let minSnapshotSyncVersion = "5.5.0"
    private let deviceIdKey = "sync.deviceId"

    /// Guards against parallel emulator launches each firing a registration.
    private var inFlight: Task<String?, Never>?

    init(
        apiClient: PRommAPIClient,
        userDefaults: UserDefaults = .standard,
        heartbeat: PHeartbeatRepository,
        serverData: PServerDataRepository? = nil
    ) {
        self.apiClient = apiClient
        self.userDefaults = userDefaults
        self.heartbeat = heartbeat
        self.serverData = serverData
    }

    func syncAPIAvailability() async -> SyncAPIAvailability {
        if let cached = heartbeat.getLastKnownServerVersion() {
            return availability(for: cached)
        }
        // The cache is only written by a successful version check, so it is
        // also empty before the first one. Empty does not mean old.
        guard let fetched = try? await heartbeat.getHeartbeat().version else { return .unknown }
        // Not cached here: that write arms HeartbeatRepository's "version
        // changed" warning, which is the version check's to raise.
        return availability(for: fetched)
    }

    private func availability(for version: String) -> SyncAPIAvailability {
        ServerVersion.compare(version, minSyncVersion) >= 0
            ? .available
            : .serverTooOld(version: version)
    }

    func snapshotSyncAvailable() async -> Bool {
        if let cached = heartbeat.getLastKnownServerVersion() {
            return ServerVersion.compare(cached, minSnapshotSyncVersion) >= 0
        }
        guard let fetched = try? await heartbeat.getHeartbeat().version else { return false }
        return ServerVersion.compare(fetched, minSnapshotSyncVersion) >= 0
    }

    private var storedDeviceId: String? {
        let v = userDefaults.string(forKey: deviceIdKey)
        return (v?.isEmpty == false) ? v : nil
    }

    /// A registered device id, registering once if needed. Nil when the server
    /// is too old or registration fails, so callers can fall back.
    func deviceId() async -> String? {
        if let id = storedDeviceId { return id }
        guard case .available = await syncAPIAvailability() else { return nil }

        if let inFlight { return await inFlight.value }
        let task = Task<String?, Never> { [apiClient, userDefaults, deviceIdKey, serverData] in
            let serverId = serverData?.currentServerId
            let request = DeviceRegisterRequest(
                name: await MainActor.run { UIDevice.current.name },
                platform: "ios",
                client: "romm-ios",
                syncMode: "api"
            )
            do {
                let device = try await apiClient.registerDevice(request)
                // The id is worth nothing on a server signed in to meanwhile.
                guard serverData?.currentServerId == serverId else { return nil }
                userDefaults.set(device.id, forKey: deviceIdKey)
                serverData?.recordDevice(id: device.id)
                self.logger.info("Registered sync device id=\(device.id)")
                return device.id
            } catch {
                self.logger.error("Device registration failed: \(error.localizedDescription)")
                return nil
            }
        }
        inFlight = task
        let result = await task.value
        inFlight = nil
        return result
    }

    func forgetDevice() {
        userDefaults.removeObject(forKey: deviceIdKey)
        logger.info("Dropped the stored sync device id, will register again")
    }

    func completeSyncSession(sessionId: String, operationsCompleted: Int, operationsFailed: Int) async throws {
        try await apiClient.completeSyncSession(
            sessionId: sessionId,
            operationsCompleted: operationsCompleted,
            operationsFailed: operationsFailed
        )
    }
}
