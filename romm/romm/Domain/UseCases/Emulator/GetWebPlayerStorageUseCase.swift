import CryptoKit
import Foundation

/// Where RomM's web player keeps its sign-in and the saves it holds back.
enum WebPlayerStorage: Equatable {
    /// The one all accounts used before they were kept apart.
    case shared
    case account(UUID)
    /// Forgotten after the game.
    case temporary
}

@MainActor
protocol PGetWebPlayerStorageUseCase {
    func execute(serverURL: URL) async -> WebPlayerStorage
}

/// The web player has a sign-in of its own. Shared between accounts, it would
/// play on as the previous user and overwrite their saves.
@MainActor
final class GetWebPlayerStorageUseCase: PGetWebPlayerStorageUseCase {
    private let serverData: PServerDataRepository
    private let session: PWebPlayerSession

    init(serverData: PServerDataRepository, session: PWebPlayerSession) {
        self.serverData = serverData
        self.session = session
    }

    func execute(serverURL: URL) async -> WebPlayerStorage {
        guard serverData.isSettled, let account = serverData.currentAccount else { return .temporary }
        let isShared = await ownsSharedStorage(account, serverURL: serverURL)
        return isShared ? .shared : .account(Self.identifier(for: account.id))
    }

    /// The old storage can hold saves that were never uploaded, so it stays
    /// with the user who is signed in there.
    private func ownsSharedStorage(_ account: KnownAccount, serverURL: URL) async -> Bool {
        if let isOwner = account.ownsSharedWebStorage { return isOwner }
        guard let userId = account.userId else { return false }
        let signIn = serverData.signInCount
        let user = await session.sharedStorageUser(serverURL: serverURL)
        guard user != .unknown, serverData.signInCount == signIn else { return false }
        let isOwner = user == .user(id: userId)
        serverData.recordSharedWebStorage(isOwner: isOwner)
        return isOwner
    }

    /// Always the same for an account, so there is nothing to store.
    static func identifier(for accountId: String) -> UUID {
        SHA256.hash(data: Data(accountId.utf8)).withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
    }
}
