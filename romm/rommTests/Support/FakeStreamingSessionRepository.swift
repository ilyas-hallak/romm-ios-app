import Foundation
@testable import romm

/// Answers in order and repeats the last one. Every call lands in `calls`.
@MainActor
final class FakeStreamingSessionRepository: PStreamingSessionRepository {
    enum Call: Equatable {
        case availability
        case claim(romId: Int, memoryCard: MemoryCardDecision?)
        case status
        case heartbeat
        case release(claimedAt: String, saving: Bool)
    }

    static let session = StreamingSession(platform: "ps2", container: "box", claimedAt: "now")
    static let room = StreamRoom(address: URL(string: "https://play.example/streaming/")!, token: StreamToken(value: "t"))

    var availabilities: [Result<StreamingAvailability, Error>] = [.success(.unavailable)]
    var claims: [Result<StreamingSession, Error>] = [.success(session)]
    var statuses: [Result<StreamingSessionStatus, Error>] = [.success(.ready(room))]
    var heartbeats: [Result<Bool, Error>] = [.success(true)]
    var releases: [Result<Void, Error>] = [.success(())]
    private(set) var calls: [Call] = []

    func availability() async throws -> StreamingAvailability {
        try await answer(.availability, from: \.availabilities)
    }

    func claim(romId: Int, memoryCard: MemoryCardDecision?) async throws -> StreamingSession {
        try await answer(.claim(romId: romId, memoryCard: memoryCard), from: \.claims)
    }

    func status(of session: StreamingSession) async throws -> StreamingSessionStatus {
        try await answer(.status, from: \.statuses)
    }

    func heartbeat(_ session: StreamingSession) async throws -> Bool {
        try await answer(.heartbeat, from: \.heartbeats)
    }

    /// Fails in a cancelled task, like `URLSession` does.
    func release(_ session: StreamingSession, saving: Bool) async throws {
        try await answer(.release(claimedAt: session.claimedAt, saving: saving), from: \.releases)
    }

    private func answer<Value>(
        _ call: Call, from answers: ReferenceWritableKeyPath<FakeStreamingSessionRepository, [Result<Value, Error>]>
    ) async throws -> Value {
        calls.append(call)
        await Task.yield()
        try Task.checkCancellation()
        let answer = self[keyPath: answers][0]
        if self[keyPath: answers].count > 1 { self[keyPath: answers].removeFirst() }
        return try answer.get()
    }
}
