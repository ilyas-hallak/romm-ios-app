import Testing
import Foundation
@testable import romm

struct StateSyncBaselineTests {

    /// A baseline written before `fromOtherEmulator` existed must still decode,
    /// with the new field read as nil ("not known") rather than failing.
    @Test func decodesOldJSONWithoutTheProvenanceKey() throws {
        let json = """
        {"serverId":30,"serverUpdatedAt":1700000000,"contentHash":"abc"}
        """.data(using: .utf8)!

        let baseline = try JSONDecoder().decode(StateSyncBaseline.self, from: json)

        #expect(baseline.serverId == 30)
        #expect(baseline.fromOtherEmulator == nil)
    }

    @Test func roundtripsTheProvenanceFlag() throws {
        let baseline = StateSyncBaseline(
            serverId: 1, serverUpdatedAt: Date(timeIntervalSince1970: 0), contentHash: "x", fromOtherEmulator: true
        )

        let data = try JSONEncoder().encode(baseline)
        let decoded = try JSONDecoder().decode(StateSyncBaseline.self, from: data)

        #expect(decoded.fromOtherEmulator == true)
    }
}
