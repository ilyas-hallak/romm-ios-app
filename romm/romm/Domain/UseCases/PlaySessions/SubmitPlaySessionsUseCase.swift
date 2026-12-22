import Foundation

protocol PSubmitPlaySessionsUseCase {
    /// Sends what is waiting for the signed-in account. Never fails, whatever
    /// could not be sent stays queued for the next call.
    func execute() async
}

/// Holds the running submission, so the app must share one instance.
final class SubmitPlaySessionsUseCase: PSubmitPlaySessionsUseCase {
    private static let maxBatchSize = 100
    private static let requiredScope = "roms.user.write"

    private let store: PPlaySessionStore
    private let repository: PPlaySessionRepository
    private let syncDevice: PSyncDeviceRepository
    private let setupRepository: PSetupRepository
    private let tokenProvider: PTokenProvider
    private let now: () -> Date
    private let logger = Logger.sync

    private var running: Task<Void, Never>?
    private var needsAnotherRun = false
    /// The sign-in the device was last registered again for. Once is enough, a
    /// server that never accepts it must not collect a new one every time.
    private var reregisteredLogin: Date?

    init(
        store: PPlaySessionStore,
        repository: PPlaySessionRepository,
        syncDevice: PSyncDeviceRepository,
        setupRepository: PSetupRepository,
        tokenProvider: PTokenProvider,
        now: @escaping () -> Date = Date.init
    ) {
        self.store = store
        self.repository = repository
        self.syncDevice = syncDevice
        self.setupRepository = setupRepository
        self.tokenProvider = tokenProvider
        self.now = now
    }

    func execute() async {
        if let running {
            needsAnotherRun = true
            await running.value
            return
        }
        let task = Task {
            repeat {
                needsAnotherRun = false
                await submitPending()
            } while needsAnotherRun
            running = nil
        }
        running = task
        await task.value
    }

    // MARK: - Private

    private func submitPending() async {
        guard let login = setupRepository.getSetupConfiguration(),
              tokenProvider.hasScope(Self.requiredScope) else { return }

        // The account is also looked up with nothing to send, so sessions from
        // this sign-in can still be matched after signing out and in again.
        let knownAccount = store.account(forLogin: login.setupDate)
        if let knownAccount, store.finishedSessions(of: knownAccount).isEmpty { return }

        guard await repository.isServerReachable(),
              case .available = await syncDevice.syncAPIAvailability(),
              let account = await resolveAccount(knownAccount, login: login) else { return }

        let pending = store.finishedSessions(of: account)
        guard !pending.isEmpty, let deviceId = await confirmedDeviceId(loginDate: login.setupDate) else { return }

        for start in stride(from: 0, to: pending.count, by: Self.maxBatchSize) {
            let batch = Array(pending[start..<min(start + Self.maxBatchSize, pending.count)])
            guard await submit(batch, deviceId: deviceId, loginDate: login.setupDate) else { return }
        }
    }

    private func resolveAccount(_ known: PlaySessionAccount?, login: SetupConfiguration) async -> PlaySessionAccount? {
        if let known { return known }
        guard let userId = try? await repository.currentUserId(), isCurrentLogin(login.setupDate) else { return nil }
        let account = PlaySessionAccount(serverURL: login.serverURL, userId: userId)
        store.setAccount(account, forLogin: login.setupDate)
        return account
    }

    /// The server silently drops a device id it does not know, so a leftover
    /// one from another account has to be found before sending.
    private func confirmedDeviceId(loginDate: Date) async -> String? {
        guard let deviceId = await syncDevice.deviceId(),
              let isKnown = try? await repository.isDeviceKnown(id: deviceId) else { return nil }
        if isKnown { return deviceId }
        guard reregisteredLogin != loginDate, isCurrentLogin(loginDate) else { return nil }
        reregisteredLogin = loginDate
        syncDevice.forgetDevice()
        return await syncDevice.deviceId()
    }

    /// Returns false when there is no point in sending more right now.
    private func submit(_ batch: [PlaySession], deviceId: String, loginDate: Date) async -> Bool {
        // Requests use whatever sign-in is current, which can change in between.
        guard isCurrentLogin(loginDate) else { return false }
        do {
            let results = try await repository.submit(batch, deviceId: deviceId)
            let settled = zip(batch, results).filter { isSettled($0, result: $1) }
            store.remove(ids: Set(settled.map(\.0.id)))
            return true
        } catch APIClientError.invalidResponse(422, let message) {
            // One bad entry fails the whole batch, halving it finds that one.
            guard batch.count > 1 else {
                logger.warning("Dropping a play session the server refuses: \(message)")
                store.remove(ids: Set(batch.map(\.id)))
                return true
            }
            let middle = batch.count / 2
            guard await submit(Array(batch[..<middle]), deviceId: deviceId, loginDate: loginDate) else { return false }
            return await submit(Array(batch[middle...]), deviceId: deviceId, loginDate: loginDate)
        } catch {
            logger.warning("Play sessions not sent, keeping them: \(error.localizedDescription)")
            return false
        }
    }

    /// The server only rejects a session that ends in its future. A clock that
    /// is a few minutes fast fixes itself, one that is off by days does not.
    private func isSettled(_ session: PlaySession, result: PlaySessionSubmitResult?) -> Bool {
        switch result {
        case .stored: return true
        case .rejected: return abs(now().timeIntervalSince(session.endTime)) > 24 * 60 * 60
        case nil: return false
        }
    }

    private func isCurrentLogin(_ loginDate: Date) -> Bool {
        setupRepository.getSetupConfiguration()?.setupDate == loginDate
    }
}
