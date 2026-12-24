import Foundation
import Testing
@testable import romm

struct SaveUploadStatusTests {
    private let lastSync = Date(timeIntervalSince1970: 1_700_000_000)

    /// An earlier sync must not make a save that never arrived look safe.
    @Test func aPendingUploadOutranksAnEarlierSync() {
        #expect(SaveUploadStatus(isSyncEnabled: true, hasPendingUploads: true, lastSync: lastSync) == .notUploaded)
    }

    @Test func syncOffIsShownWhateverHappenedBefore() {
        #expect(SaveUploadStatus(isSyncEnabled: false, hasPendingUploads: false, lastSync: lastSync) == .syncOff)
    }

    @Test func withoutPendingUploadsTheLastSyncDecides() {
        #expect(SaveUploadStatus(isSyncEnabled: true, hasPendingUploads: false, lastSync: lastSync) == .onServer(lastSync))
        #expect(SaveUploadStatus(isSyncEnabled: true, hasPendingUploads: false, lastSync: nil) == .neverSynced)
    }
}
