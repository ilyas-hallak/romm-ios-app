import Testing
import Foundation
@testable import romm

// "Last Played" has to reflect whichever side actually knows about the most
// recent play: the local stamp only covers this device, the server only
// covers plays reported back to it (and never knows about an offline play).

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
