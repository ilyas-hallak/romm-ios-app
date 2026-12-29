import Foundation

/// What the server's web player keeps in the app's browser storage, for every
/// account that played on it. It holds saves the server has not taken yet, but
/// the app cannot tell whether there are any.
@MainActor
protocol PWebPlayerDataRepository {
    func hasData() async -> Bool
    /// Leaves cookies and settings alone, so no server loses its sign in.
    func deleteAll() async
}
