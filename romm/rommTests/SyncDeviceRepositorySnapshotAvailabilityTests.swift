//
//  SyncDeviceRepositorySnapshotAvailabilityTests.swift
//  rommTests
//
//  `snapshotSyncAvailable()` gates everything snapshot-sync on RomM >= 5.5.0,
//  the same cached-else-fetched version source `syncAPIAvailability()` uses.
//

import Foundation
import Testing
@testable import romm

@MainActor
struct SyncDeviceRepositorySnapshotAvailabilityTests {

    private func makeRepository(cachedVersion: String?, heartbeatResult: Result<Heartbeat, Error>? = nil) -> SyncDeviceRepository {
        let heartbeat = FakeHeartbeatRepository()
        heartbeat.cachedVersion = cachedVersion
        if let heartbeatResult {
            heartbeat.heartbeatResult = heartbeatResult
        }
        return SyncDeviceRepository(apiClient: FakeAPIClient(), heartbeat: heartbeat)
    }

    @Test func falseForAServerOlderThan550() async {
        let repository = makeRepository(cachedVersion: "5.4.1")
        #expect(await repository.snapshotSyncAvailable() == false)
    }

    @Test func trueForExactly550() async {
        let repository = makeRepository(cachedVersion: "5.5.0")
        #expect(await repository.snapshotSyncAvailable() == true)
    }

    @Test func trueForANewerPatchLike552() async {
        let repository = makeRepository(cachedVersion: "5.5.2")
        #expect(await repository.snapshotSyncAvailable() == true)
    }

    @Test func falseWhenTheVersionCannotBeEstablished() async {
        let repository = makeRepository(cachedVersion: nil, heartbeatResult: .failure(FakeHeartbeatError()))
        #expect(await repository.snapshotSyncAvailable() == false)
    }

    @Test func fallsBackToAFreshHeartbeatWhenNothingIsCached() async {
        let repository = makeRepository(cachedVersion: nil, heartbeatResult: .success(Heartbeat(version: "5.5.0")))
        #expect(await repository.snapshotSyncAvailable() == true)
    }
}
