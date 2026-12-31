import Testing
import Foundation
@testable import romm

struct ResponseSummaryTests {

    private func describe(_ json: String) -> String {
        ResponseSummary.describe(Data(json.utf8))
    }

    @Test func listsKeysAndLengthOfAnObjectWithoutItsValues() {
        let json = #"{"username":"jane","email":"jane@example.org","id":7}"#
        #expect(describe(json) == "object with keys [email, id, username], \(json.utf8.count) bytes")
    }

    @Test func describesAnArrayByItsFirstItem() {
        let json = #"[{"username":"jane"},{"username":"john"}]"#
        #expect(describe(json) == "array of 2, first with keys [username], \(json.utf8.count) bytes")
    }

    @Test func namesNestedObjectsOnlyByTheirKey() {
        let summary = describe(#"{"user":{"nickname":"jane"}}"#)
        #expect(summary.contains("[user]"))
        #expect(!summary.contains("jane"))
    }

    @Test func hidesKeysThatAreDataThemselves() {
        let summary = describe(#"{"jane@example.org":1,"saves/jane.srm":2,"total":3}"#)
        #expect(summary.contains("[total] and 2 more"))
        #expect(!summary.contains("jane"))
    }

    @Test func limitsTheNumberOfKeys() {
        let keys = (0..<50).map { "key_" + String(repeating: "x", count: $0 + 1) }
        let json = "{" + keys.map { "\"\($0)\":1" }.joined(separator: ",") + "}"
        #expect(describe(json).contains("and 10 more"))
    }

    @Test(arguments: ["<html>jane</html>", "", #"{"username":"jane""#])
    func saysNothingAboutContentThatIsNotJSON(body: String) {
        #expect(describe(body) == "not JSON, \(body.utf8.count) bytes")
    }

    @Test func hidesASingleValue() {
        #expect(describe(#""jane""#) == "single value, 6 bytes")
    }

    // MARK: - Error bodies

    @Test func keepsAKnownServerMessage() {
        #expect(ResponseSummary.describeError(#"{"detail":"A library scan is already running"}"#)
            == "A library scan is already running")
        #expect(ResponseSummary.describeError("Forbidden") == "Forbidden")
    }

    @Test(arguments: [
        #"{"detail":"User jane not found"}"#,
        #"{"detail":[{"loc":["body","username"],"input":"jane"}]}"#,
        "Forbidden for jane",
        ""
    ])
    func hidesAnyOtherErrorBody(body: String) {
        let summary = ResponseSummary.describeError(body)
        #expect(!summary.contains("jane"))
        #expect(summary.hasSuffix("\(body.utf8.count) bytes"))
    }
}
