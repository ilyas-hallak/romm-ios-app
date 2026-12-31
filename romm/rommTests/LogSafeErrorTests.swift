import Testing
import Foundation
@testable import romm

/// Server answers can repeat what the user typed. The app may show them, the log may not.
struct LogSafeErrorTests {

    private static let body = #"{"detail":"User jane not found"}"#

    static let errorsWithServerText: [any Error] = [
        APIClientError.invalidResponse(422, body),
        APIClientError.conflict(body),
        APIClientError.networkError(APIClientError.invalidResponse(500, body)),
        APIClientError.decodingError(APIClientError.invalidResponse(500, body)),
        APIClientError.cloudflareProtection(body),
        HeartbeatError.networkError(APIClientError.invalidResponse(404, body)),
        HeartbeatError.decodingError(APIClientError.invalidResponse(200, body)),
        SyncPreviewError.negotiationFailed(body),
        LocalROMDownloadError.downloadFailed(body),
        ScanStartError.refused("User jane may not scan")
    ]

    @Test(arguments: errorsWithServerText)
    func hidesTheServerTextInEveryFormUsedForLogging(error: any Error) {
        #expect(!error.logText.contains("jane"))
        #expect(!"\(error)".contains("jane"))
        #expect(!"\(Optional(error) as Any)".contains("jane"))
    }

    @Test func keepsTheStatusAndTheFieldNames() {
        #expect(APIClientError.invalidResponse(422, Self.body).logText
            == "HTTP 422: object with keys [detail], \(Self.body.utf8.count) bytes")
    }

    @Test func leavesTheTextForTheUserAlone() {
        #expect(APIClientError.invalidResponse(422, Self.body).localizedDescription == "Server error (422): \(Self.body)")
        #expect(APIClientError.conflict("slot moved").localizedDescription == "Conflict: slot moved")
        #expect(SyncPreviewError.negotiationFailed("timeout").localizedDescription == "timeout")
        #expect(ScanStartError.refused("busy").localizedDescription == "busy")
    }

    @Test func keepsOrdinaryErrorsReadable() {
        let error = URLError(.timedOut)
        #expect(error.logText == error.localizedDescription)
        #expect(APIClientError.networkError(error).logText.contains("-1001"))
    }
}
