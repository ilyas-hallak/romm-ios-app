import Foundation

/// Who is signed in to RomM's web pages, which is separate from the app's own
/// sign-in.
enum WebPlayerUser: Equatable {
    case user(id: Int)
    case nobody
    /// The server did not answer.
    case unknown
}

@MainActor
protocol PWebPlayerSession {
    /// Asks with the storage all accounts shared before it was kept apart.
    func sharedStorageUser(serverURL: URL) async -> WebPlayerUser
}
