import Foundation

nonisolated extension APIClientError: LogSafeError {
    var logDescription: String {
        switch self {
        case .invalidResponse(let code, let body):
            return "HTTP \(code): \(ResponseSummary.describeError(body))"
        case .conflict(let body):
            return "HTTP 409: \(ResponseSummary.describeError(body))"
        case .networkError(let error):
            return "Network error \((error as NSError).code): \(error.logText)"
        case .decodingError(let error):
            return "Data decoding error: \(error.logText)"
        case .noConfiguration, .noCredentials, .invalidURL, .authenticationRequired, .cloudflareProtection:
            return localizedDescription
        }
    }
}

nonisolated extension HeartbeatError: LogSafeError {
    var logDescription: String {
        switch self {
        case .decodingError(let error):
            return "Invalid server response: \(error.logText)"
        case .networkError(let error):
            return error.logText
        case .serverVersionChanged, .serverVersionTooLow, .serverVersionTooHigh:
            return localizedDescription
        }
    }
}

// The next ones only carry the finished text of the error behind them, which
// was logged where it happened.

nonisolated extension SyncPreviewError: LogSafeError {
    var logDescription: String {
        guard case .negotiationFailed = self else { return localizedDescription }
        return "Sync negotiation failed"
    }
}

nonisolated extension LocalROMDownloadError: LogSafeError {
    var logDescription: String {
        guard case .downloadFailed = self else { return localizedDescription }
        return "Download failed"
    }
}

nonisolated extension ScanStartError: LogSafeError {
    var logDescription: String {
        switch self {
        case .refused(let message):
            return "Scan refused: \(ResponseSummary.describeError(message))"
        }
    }
}
