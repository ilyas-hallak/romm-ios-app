import Testing
import Foundation
@testable import romm

// Covers DownloadedROM.effectiveLastPlayed's local/server merge rules.

struct DownloadedROMLastPlayedMergeTests {

    @Test func serverNewerThanLocalWins() {
        let local = Date(timeIntervalSince1970: 100)
        let server = Date(timeIntervalSince1970: 200)

        #expect(DownloadedROM.effectiveLastPlayed(local: local, server: server) == server)
    }

    @Test func localNewerThanServerWins() {
        let local = Date(timeIntervalSince1970: 200)
        let server = Date(timeIntervalSince1970: 100)

        #expect(DownloadedROM.effectiveLastPlayed(local: local, server: server) == local)
    }

    @Test func onlyLocalPresentIsKept() {
        let local = Date(timeIntervalSince1970: 100)

        #expect(DownloadedROM.effectiveLastPlayed(local: local, server: nil) == local)
    }

    @Test func onlyServerPresentIsAdopted() {
        let server = Date(timeIntervalSince1970: 100)

        #expect(DownloadedROM.effectiveLastPlayed(local: nil, server: server) == server)
    }

    @Test func neitherPresentStaysNil() {
        #expect(DownloadedROM.effectiveLastPlayed(local: nil, server: nil) == nil)
    }
}
