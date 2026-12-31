import Foundation

/// An error whose user-facing text can repeat what the server answered, and so
/// a user name or anything else that was sent to it. The log gets its own text.
nonisolated protocol LogSafeError: Error, CustomStringConvertible {
    var logDescription: String { get }
}

nonisolated extension LogSafeError {
    /// Also covers `"\(error)"`, including errors that wrap this one.
    var description: String { logDescription }
}

nonisolated extension Error {
    /// Use this instead of `localizedDescription` in log messages.
    var logText: String {
        (self as? any LogSafeError)?.logDescription ?? localizedDescription
    }
}
