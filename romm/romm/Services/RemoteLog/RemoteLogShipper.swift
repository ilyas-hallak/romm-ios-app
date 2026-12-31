#if REMOTE_LOGS
import Foundation
import os

/// Sends log lines to the log server in batches. Callers only append to a
/// bounded buffer, so a slow or missing server never holds up the app.
actor RemoteLogShipper {
    /// Sends a request and returns the HTTP status.
    typealias Transport = @Sendable (URLRequest) async throws -> Int

    nonisolated struct Limits: Sendable {
        /// About 40 minutes of a running game while sending is paused.
        var capacity = 5_000
        var flushThreshold = 100
        var maxBatch = 500
        var flushInterval: Duration = .seconds(5)
        var maxRetryDelay: Duration = .seconds(300)
    }

    /// Nil when the build carries no server, then nothing is collected.
    static let shared = makeShared()

    private enum Outcome {
        case delivered, unreachable, refusedBatch, refusedCredentials
    }

    private let configuration: RemoteLogConfiguration
    private let context: RemoteLogContext
    private let limits: Limits
    private let transport: Transport

    private var buffer: [RemoteLogRecord] = []
    private var dropped = 0
    /// Lines delivered so far. Gives every line of a session its number, since
    /// lines of the same millisecond have no order of their own on the server.
    private var delivered = 0
    private var failures = 0
    private var endpointIndex = 0
    private var isSending = false
    private var isStopped = false
    private(set) var isPaused = false
    private var lastSuccess: Date?
    private var scheduledFlush: Task<Void, Never>?
    private var scheduledFlushIsImmediate = false

    init(
        configuration: RemoteLogConfiguration,
        context: RemoteLogContext,
        limits: Limits = Limits(),
        transport: @escaping Transport = RemoteLogShipper.urlSessionTransport()
    ) {
        self.configuration = configuration
        self.context = context
        self.limits = limits
        self.transport = transport
    }

    var status: RemoteLogStatus {
        if isStopped { return .credentialsRefused }
        if isPaused { return .paused(waiting: buffer.count) }
        if failures > 0 { return .failing(lastSuccess: lastSuccess) }
        return lastSuccess.map { .working(lastSuccess: $0) } ?? .nothingSentYet
    }

    func enqueue(_ record: RemoteLogRecord) {
        guard !isStopped else { return }
        buffer.append(record)
        trimBuffer()
        scheduleFlush()
    }

    /// Paused, lines are still collected and go out once sending resumes. That
    /// way a game can be compared with and without sending. Not remembered
    /// across launches, or a forgotten pause would lose every later log.
    func setPaused(_ paused: Bool) {
        guard paused != isPaused else { return }
        isPaused = paused
        enqueue(RemoteLogRecord(
            time: Date(), level: "notice", category: "RemoteLog",
            message: paused ? "sending paused" : "sending resumed", source: ""
        ))
    }

    /// Sends everything that is waiting, until the buffer is empty or a batch
    /// does not get through.
    func flush() async {
        guard !isSending, !isStopped, !isPaused else { return }
        isSending = true
        defer {
            isSending = false
            scheduleFlush()
        }

        // Every log call hands its line over in a task of its own, so they can
        // arrive out of order.
        buffer.sort { $0.time < $1.time }

        while !buffer.isEmpty, !isPaused {
            // Taken out while sending, new lines may push old ones out meanwhile.
            let batch = Array(buffer.prefix(limits.maxBatch))
            buffer.removeFirst(batch.count)
            let reportedDrops = dropped

            switch await send(batch, reportedDrops: reportedDrops) {
            case .delivered:
                failures = 0
                lastSuccess = Date()
                dropped -= reportedDrops
                delivered += batch.count + (reportedDrops > 0 ? 1 : 0)
            case .refusedBatch:
                // The same batch would be refused again.
                dropped += batch.count
                failures += 1
                return
            case .unreachable:
                buffer.insert(contentsOf: batch, at: 0)
                trimBuffer()
                failures += 1
                return
            case .refusedCredentials:
                isStopped = true
                buffer.removeAll()
                os.Logger(subsystem: Bundle.main.bundleIdentifier ?? context.app, category: "RemoteLog")
                    .error("Log server refused the credentials, sending is off until the next launch")
                return
            }
        }
    }

    // MARK: - Scheduling

    private func scheduleFlush() {
        guard !isSending, !isStopped, !isPaused, !buffer.isEmpty else { return }
        let immediate = failures == 0 && buffer.count >= limits.flushThreshold
        if scheduledFlush != nil, scheduledFlushIsImmediate || !immediate { return }

        scheduledFlush?.cancel()
        scheduledFlushIsImmediate = immediate
        let delay = immediate ? .zero : nextDelay
        scheduledFlush = Task(priority: .utility) { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.runScheduledFlush()
        }
    }

    private func runScheduledFlush() async {
        scheduledFlush = nil
        await flush()
    }

    /// Doubles with every failure, so an absent server costs next to nothing.
    private var nextDelay: Duration {
        min(limits.flushInterval * (1 << min(failures, 10)), limits.maxRetryDelay)
    }

    private func trimBuffer() {
        let overflow = buffer.count - limits.capacity
        guard overflow > 0 else { return }
        buffer.removeFirst(overflow)
        dropped += overflow
    }

    // MARK: - Sending

    private func send(_ batch: [RemoteLogRecord], reportedDrops: Int) async -> Outcome {
        var records = batch
        if reportedDrops > 0, let first = batch.first {
            records.insert(RemoteLogRecord(
                time: first.time, level: "warning", category: "RemoteLog",
                message: "\(reportedDrops) log lines were dropped before this one", source: ""
            ), at: 0)
        }
        let body = RemoteLogEncoder.encode(records, firstSequence: delivered + 1, context: context)

        for _ in configuration.endpoints {
            guard let request = configuration.request(to: configuration.endpoints[endpointIndex], body: body) else {
                useNextEndpoint()
                continue
            }
            do {
                return outcome(forStatus: try await transport(request))
            } catch {
                useNextEndpoint()
            }
        }
        return .unreachable
    }

    private func useNextEndpoint() {
        endpointIndex = (endpointIndex + 1) % configuration.endpoints.count
    }

    private func outcome(forStatus status: Int) -> Outcome {
        switch status {
        case 200..<300: .delivered
        case 401, 403: .refusedCredentials
        case 408, 429, 500...: .unreachable
        default: .refusedBatch
        }
    }

    /// A session of its own: no cookies or cache, and never over cellular, the
    /// server only exists on the home network.
    nonisolated static func urlSessionTransport(timeout: TimeInterval = 10) -> Transport {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout * 2
        configuration.allowsCellularAccess = false
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        return { request in
            let (_, response) = try await session.data(for: request)
            return (response as? HTTPURLResponse)?.statusCode ?? 0
        }
    }

    private static func makeShared() -> RemoteLogShipper? {
        // Unit tests run inside the app and would send their made-up errors.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              let configuration = RemoteLogConfiguration.load() else { return nil }
        return RemoteLogShipper(configuration: configuration, context: .current(app: "romm"))
    }
}
#endif
