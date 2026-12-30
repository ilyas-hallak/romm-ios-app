import Foundation

/// Asked when nothing tells whose local data the app is looking at.
enum SignInQuestion: Equatable, Identifiable {
    struct AccountOption: Equatable, Identifiable {
        let id: String
        let username: String
    }

    /// The address is new, and the server might be one from before.
    case sameServer(serverId: String, previousURL: String)
    /// The server does not say who is signed in.
    case whichAccount([AccountOption])
    /// There are saves from before they were kept per account.
    case ownsSaves(username: String?)

    var id: String {
        switch self {
        case .sameServer: return "sameServer"
        case .whichAccount: return "whichAccount"
        case .ownsSaves: return "ownsSaves"
        }
    }
}

enum SignInAnswer: Equatable {
    case sameServer(Bool)
    /// `nil` stands for an account not seen before.
    case account(id: String?)
    case ownsSaves(Bool)
}

enum ServerDataActivation: Equatable {
    /// `isSwitch` when other games may be listed than before.
    case activated(isSwitch: Bool)
    case needsAnswer(SignInQuestion)
}

@MainActor
protocol PActivateServerDataUseCase {
    /// Finds out which server and account the app is signed in to and
    /// switches the local data over to them.
    func execute() async -> ServerDataActivation
    /// Goes on after a question, there can be another one.
    func answer(_ answer: SignInAnswer) async -> ServerDataActivation
    /// Checks a device id the server has not answered for yet, once it can be
    /// reached.
    func confirmDevice() async
    /// Compares the user the server names with the account that was activated.
    /// - Returns: false when it was the wrong one and has to be found again.
    func confirmAccount(_ user: User) -> Bool
}

@MainActor
final class ActivateServerDataUseCase: PActivateServerDataUseCase {
    private enum Identity {
        case user(User)
        /// The token may not read its own user.
        case refused
        case unreachable
    }

    private enum ServerChoice {
        case known(KnownServer)
        case new

        var server: KnownServer? {
            if case .known(let server) = self { return server }
            return nil
        }
    }

    /// What one sign-in has found out so far.
    private struct Attempt {
        var server: ServerChoice?
        var unclearServer: KnownServer?
        var identity: Identity?
        var account: SignInAnswer?
        var ownsSaves: Bool?
    }

    private let setupRepository: PSetupRepository
    private let authRepository: PAuthRepository
    private let apiClient: PRommAPIClient
    private let serverData: PServerDataRepository
    private let downloads: PDownloadCancelling
    private let identityTimeout: Duration
    private var attempt = Attempt()

    init(
        setupRepository: PSetupRepository,
        authRepository: PAuthRepository,
        apiClient: PRommAPIClient,
        serverData: PServerDataRepository,
        downloads: PDownloadCancelling,
        identityTimeout: Duration = .seconds(8)
    ) {
        self.setupRepository = setupRepository
        self.authRepository = authRepository
        self.apiClient = apiClient
        self.serverData = serverData
        self.downloads = downloads
        self.identityTimeout = identityTimeout
    }

    func execute() async -> ServerDataActivation {
        attempt = Attempt()
        return await resolve()
    }

    func answer(_ answer: SignInAnswer) async -> ServerDataActivation {
        switch answer {
        case .sameServer(let isSame): attempt.server = isSame ? attempt.unclearServer.map(ServerChoice.known) : .new
        case .account: attempt.account = answer
        case .ownsSaves(let isOwner): attempt.ownsSaves = isOwner
        }
        return await resolve()
    }

    func confirmDevice() async {
        guard let account = serverData.currentAccount, let deviceId = account.deviceId,
              account.isDeviceConfirmed != true else { return }
        let signIn = serverData.signInCount
        let answer = await isRegistered(deviceId)
        guard serverData.signInCount == signIn else { return }
        switch answer {
        case true?: serverData.recordDevice(id: deviceId)
        case false?: serverData.dropDevice(id: deviceId)
        case nil: break
        }
    }

    func confirmAccount(_ user: User) -> Bool {
        guard let config = setupRepository.getSetupConfiguration() else { return true }
        return serverData.settle(userId: user.id, name: user.username, signInAt: config.setupDate)
    }

    // MARK: - Finding server and account

    private func resolve() async -> ServerDataActivation {
        guard let config = setupRepository.getSetupConfiguration() else { return .activated(isSwitch: false) }
        let urls = [config.serverURL, config.alternativeServerURL].compactMap { $0 }
        guard let choice = await findServer(at: urls) else {
            let unclear = attempt.unclearServer
            return .needsAnswer(.sameServer(serverId: unclear?.id ?? "", previousURL: unclear?.urls.first ?? ""))
        }
        attempt.server = choice

        let account: AccountChoice
        var isSettled = true
        var username: String?
        if let current = settledAccount(on: choice.server, signInAt: config.setupDate) {
            account = .known(id: current.id)
            username = current.username
        } else {
            let identity = await identify()
            attempt.identity = identity
            if case .user(let user) = identity { username = user.username }
            if case .unreachable = identity { isSettled = false }
            switch findAccount(for: identity, on: choice.server, signInAt: config.setupDate) {
            case .needsAnswer(let question): return .needsAnswer(question)
            case .found(let found): account = found
            }
        }

        if isSettled, attempt.ownsSaves == nil, needsLegacyAnswer(account, on: choice.server) {
            return .needsAnswer(.ownsSaves(username: username))
        }
        return .activated(isSwitch: activate(
            account, on: choice.server, urls: urls, signInAt: config.setupDate, isSettled: isSettled
        ))
    }

    /// Known without asking the server, so the app starts without a connection.
    private func settledAccount(on server: KnownServer?, signInAt: Date) -> KnownAccount? {
        guard let server, server.id == serverData.currentServerId,
              serverData.isSettled(forSignInAt: signInAt) else { return nil }
        return serverData.currentAccount
    }

    /// `nil` when the user has to say.
    private func findServer(at urls: [String]) async -> ServerChoice? {
        if let known = attempt.server { return known }
        if let known = serverData.knownServer(matching: urls) { return .known(known) }
        for server in serverData.knownServers() {
            switch await knowsThisDevice(server) {
            case true?: return .known(server)
            case false?: continue
            case nil: attempt.unclearServer = attempt.unclearServer ?? server
            }
        }
        return attempt.unclearServer == nil ? .new : nil
    }

    private enum AccountSearch {
        case found(AccountChoice)
        case needsAnswer(SignInQuestion)
    }

    private func findAccount(for identity: Identity, on server: KnownServer?, signInAt: Date) -> AccountSearch {
        let accounts = server?.accounts ?? []
        let unnamed = accounts.last { $0.userId == nil }
        if case .user(let user) = identity {
            let choice = AccountChoice.user(id: user.id, name: user.username)
            guard let unnamed, !accounts.contains(where: { $0.userId == user.id }) else { return .found(choice) }
            let isOwner = unnamed.addedBySignInAt == signInAt ? true : attempt.ownsSaves
            guard let isOwner else { return .needsAnswer(.ownsSaves(username: user.username)) }
            guard isOwner else { return .found(choice) }
            serverData.claim(accountId: unnamed.id, userId: user.id, name: user.username)
            return .found(.known(id: unnamed.id))
        }

        if let unnamed, unnamed.addedBySignInAt == signInAt { return .found(.known(id: unnamed.id)) }
        if case .account(let id) = attempt.account { return .found(id.map { .known(id: $0) } ?? .unnamed) }
        let options = accounts.filter { $0.userId != nil }.map {
            SignInQuestion.AccountOption(id: $0.id, username: $0.username ?? String(localized: "Unnamed account"))
        }
        if !options.isEmpty { return .needsAnswer(.whichAccount(options)) }
        guard let unnamed else { return .found(.unnamed) }
        if case .unreachable = identity { return .found(.known(id: unnamed.id)) }
        guard let isOwner = attempt.ownsSaves else { return .needsAnswer(.ownsSaves(username: nil)) }
        return .found(isOwner ? .known(id: unnamed.id) : .unnamed)
    }

    private func needsLegacyAnswer(_ account: AccountChoice, on server: KnownServer?) -> Bool {
        var accountId: String?
        switch account {
        case .known(let id): accountId = id
        case .user(let userId, _): accountId = server?.accounts.first { $0.userId == userId }?.id
        case .unnamed: break
        }
        return serverData.needsLegacyAnswer(accountId: accountId, serverId: server?.id)
    }

    /// A download still running for the old account would be filed under the
    /// new one, so it has to stop first.
    private func activate(
        _ account: AccountChoice, on server: KnownServer?, urls: [String], signInAt: Date, isSettled: Bool
    ) -> Bool {
        let previousId = serverData.currentAccountId
        if previousId != nil, previousId != knownId(of: account, on: server) {
            downloads.cancelAll()
            downloads.clearCompleted()
        }
        serverData.activate(account, serverId: server?.id, urls: urls, signInAt: signInAt, isSettled: isSettled)
        if let isOwner = attempt.ownsSaves { serverData.answerLegacyQuestion(isOwner: isOwner) }
        let hasNewAccount = previousId != nil && previousId != serverData.currentAccountId
        return hasNewAccount || attempt.ownsSaves == false
    }

    private func knownId(of account: AccountChoice, on server: KnownServer?) -> String? {
        switch account {
        case .known(let id): return id
        case .user(let userId, _): return server?.accounts.first { $0.userId == userId }?.id
        case .unnamed: return nil
        }
    }

    // MARK: - Asking the server

    /// The app must not hang at launch when the server is out of reach.
    private func identify() async -> Identity {
        if let identity = attempt.identity { return identity }
        let request = Task { try await authRepository.getCurrentUser() }
        let timeout = Task {
            try await Task.sleep(for: identityTimeout)
            request.cancel()
        }
        defer { timeout.cancel() }
        do {
            guard let user = try await request.value else { return .unreachable }
            return .user(user)
        } catch AuthError.forbidden {
            return .refused
        } catch {
            return .unreachable
        }
    }

    /// A server only knows a device that was registered there, and only tells
    /// the user it belongs to. `nil` when it gives no clear answer.
    private func knowsThisDevice(_ server: KnownServer) async -> Bool? {
        let accounts = server.accounts.filter { $0.isDeviceConfirmed == true && $0.deviceId != nil }
        guard !accounts.isEmpty else { return nil }
        let identity = await identify()
        attempt.identity = identity
        var isOther = false
        for account in accounts {
            let isKnown = await isRegistered(account.deviceId ?? "")
            if isKnown == true { return true }
            if isKnown == false, case .user(let user) = identity, user.id == account.userId { isOther = true }
        }
        return isOther ? false : nil
    }

    /// `nil` when the server gives no clear answer.
    private func isRegistered(_ deviceId: String) async -> Bool? {
        do {
            return try await apiClient.getDevice(id: deviceId).id == deviceId ? true : nil
        } catch APIClientError.invalidResponse(404, _) {
            return false
        } catch {
            return nil
        }
    }
}
