#if REMOTE_LOGS
import Foundation
import Testing
@testable import romm

/// Answers requests from a script and remembers them. Repeats the last answer.
private actor FakeLogServer {
    enum Answer { case status(Int), offline }

    private var answers: [Answer]
    private(set) var requests: [URLRequest] = []

    init(_ answers: Answer...) { self.answers = answers }

    func handle(_ request: URLRequest) throws -> Int {
        requests.append(request)
        let answer = answers.count > 1 ? answers.removeFirst() : answers[0]
        switch answer {
        case .status(let status): return status
        case .offline: throw URLError(.cannotConnectToHost)
        }
    }

    var servers: [String] {
        requests.compactMap(\.url).map { "\($0.host() ?? ""):\($0.port ?? 80)" }
    }

    func lines(ofRequest index: Int) throws -> [[String: String]] {
        try #require(requests[index].httpBody).split(separator: UInt8(ascii: "\n")).map {
            let line = try #require(try JSONSerialization.jsonObject(with: Data($0)) as? [String: Any])
            return line.mapValues { "\($0)" }
        }
    }
}

struct RemoteLogTests {
    private static let configuration = RemoteLogConfiguration(
        endpoints: [.init(host: "logs.example", port: 9428), .init(host: "192.0.2.1", port: 8088)], user: "writer", password: "p&ss//w0rd"
    )
    private static let context = RemoteLogContext(
        app: "romm", version: "1.0", build: "7", platform: "tvOS",
        deviceModel: "AppleTV14,1", sessionID: "session", buildType: "test"
    )

    /// The long interval keeps the timer out of tests that flush by hand.
    private func makeShipper(
        _ server: FakeLogServer, capacity: Int = 100, threshold: Int = 1_000, interval: Duration = .seconds(600)
    ) -> RemoteLogShipper {
        RemoteLogShipper(
            configuration: Self.configuration,
            context: Self.context,
            limits: .init(capacity: capacity, flushThreshold: threshold, maxBatch: 10, flushInterval: interval),
            transport: { try await server.handle($0) }
        )
    }

    private func record(_ message: String, after seconds: TimeInterval = 0) -> RemoteLogRecord {
        RemoteLogRecord(
            time: Date(timeIntervalSince1970: 1_700_000_000.125 + seconds),
            level: "info", category: "Network", message: message, source: "File:1"
        )
    }

    @Test func sendsTheAgreedFormat() async throws {
        let server = FakeLogServer(.status(200))
        let shipper = makeShipper(server)
        await shipper.enqueue(record("line one\nline two"))
        await shipper.flush()

        let request = try #require(await server.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "http://logs.example:9428/insert/jsonline"
            + "?_stream_fields=app,platform,build_type&_time_field=time&_msg_field=message")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/stream+json")
        let credentials = Data("writer:p&ss//w0rd".utf8).base64EncodedString()
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Basic \(credentials)")

        #expect(try await server.lines(ofRequest: 0) == [[
            "time": "2023-11-14T22:13:20.125Z", "level": "info", "message": "line one\nline two",
            "category": "Network", "source": "File:1", "seq": "1", "app": "romm", "version": "1.0", "build": "7",
            "platform": "tvOS", "device_model": "AppleTV14,1", "session_id": "session", "build_type": "test"
        ]])
    }

    @Test func numbersLinesInTheOrderTheyWereLogged() async throws {
        let server = FakeLogServer(.status(200), .status(503), .status(200))
        let shipper = makeShipper(server)
        await shipper.enqueue(record("second", after: 0.0002))
        await shipper.enqueue(record("first", after: 0.0001))
        await shipper.flush()
        await shipper.enqueue(record("third", after: 1))
        await shipper.flush()
        await shipper.flush()

        #expect(try await server.lines(ofRequest: 0).map { $0["message"] } == ["first", "second"])
        #expect(try await server.lines(ofRequest: 0).map { $0["seq"] } == ["1", "2"])
        // A batch that is sent again keeps its numbers.
        #expect(try await server.lines(ofRequest: 1).map { $0["seq"] } == ["3"])
        #expect(try await server.lines(ofRequest: 2).map { $0["seq"] } == ["3"])
    }

    @Test func takesVersionAndBuildFromTheBundle() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).bundle")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: url) }
        let info = ["CFBundleIdentifier": "test.\(UUID().uuidString)",
                    "CFBundleShortVersionString": "4.3", "CFBundleVersion": "61"]
        try PropertyListEncoder().encode(info).write(to: url.appending(path: "Info.plist"))

        let context = RemoteLogContext.current(app: "romm", bundle: try #require(Bundle(url: url)))
        #expect(context.version == "4.3")
        #expect(context.build == "61")
    }

    @Test func fallsBackToTheAddressAndStaysThere() async {
        let server = FakeLogServer(.offline, .status(200))
        let shipper = makeShipper(server)
        await shipper.enqueue(record("a"))
        await shipper.flush()
        await shipper.enqueue(record("b"))
        await shipper.flush()

        #expect(await server.servers == ["logs.example:9428", "192.0.2.1:8088", "192.0.2.1:8088"])
    }

    @Test func keepsLinesInOrderWhileTheServerIsAway() async throws {
        let server = FakeLogServer(.offline, .offline, .status(503), .status(200))
        let shipper = makeShipper(server)
        await shipper.enqueue(record("a"))
        await shipper.flush()
        #expect(await shipper.status == .failing(lastSuccess: nil))
        await shipper.enqueue(record("b"))
        await shipper.flush()
        await shipper.flush()

        #expect(try await server.lines(ofRequest: 3).map { $0["message"] } == ["a", "b"])
        guard case .working = await shipper.status else {
            Issue.record("a delivered batch has to show up in the status")
            return
        }
    }

    @Test func fullBufferDropsTheOldestLinesAndSaysSo() async throws {
        let server = FakeLogServer(.status(200))
        let shipper = makeShipper(server, capacity: 3)
        for index in 1...5 { await shipper.enqueue(record("\(index)")) }
        await shipper.flush()

        #expect(try await server.lines(ofRequest: 0).map { $0["message"] }
            == ["2 log lines were dropped before this one", "3", "4", "5"])
    }

    @Test func keepsLinesWhilePausedAndSendsThemLater() async throws {
        let server = FakeLogServer(.status(200))
        let shipper = makeShipper(server)
        await shipper.setPaused(true)
        await shipper.enqueue(record("played without sending"))
        await shipper.flush()
        #expect(await server.requests.isEmpty)
        #expect(await shipper.status == .paused(waiting: 2))

        await shipper.setPaused(false)
        await shipper.flush()
        #expect(try await Set(server.lines(ofRequest: 0).compactMap { $0["message"] })
            == ["sending paused", "played without sending", "sending resumed"])
    }

    @Test func stopsAfterRefusedCredentials() async {
        let server = FakeLogServer(.status(401))
        let shipper = makeShipper(server)
        await shipper.enqueue(record("a"))
        await shipper.flush()
        await shipper.enqueue(record("b"))
        await shipper.flush()

        #expect(await server.requests.count == 1)
        #expect(await shipper.status == .credentialsRefused)
    }

    @Test func givesUpOnABatchTheServerCannotRead() async throws {
        let server = FakeLogServer(.status(400), .status(200))
        let shipper = makeShipper(server)
        await shipper.enqueue(record("bad"))
        await shipper.flush()
        await shipper.enqueue(record("good"))
        await shipper.flush()

        #expect(try await server.lines(ofRequest: 1).map { $0["message"] }
            == ["1 log lines were dropped before this one", "good"])
    }

    @Test(.timeLimit(.minutes(1)))
    func sendsByItselfOnceEnoughLinesWait() async throws {
        let server = FakeLogServer(.status(200))
        let shipper = makeShipper(server, threshold: 3)
        for index in 1...3 { await shipper.enqueue(record("\(index)")) }

        while await server.requests.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(try await server.lines(ofRequest: 0).count == 3)
    }

    @Test(.timeLimit(.minutes(1)))
    func sendsAFewLinesAfterTheInterval() async throws {
        let server = FakeLogServer(.status(200))
        let shipper = makeShipper(server, interval: .milliseconds(20))
        await shipper.enqueue(record("a"))

        while await server.requests.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func readsTheSettingsFileOfTheBuild() throws {
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict><key>endpoints</key><array>
        <dict><key>host</key><string>logs.example</string><key>port</key><integer>9428</integer></dict></array>
        <key>user</key><string>writer</string>
        <key>password</key><string>a&amp;b</string></dict></plist>
        """
        let configuration = try #require(RemoteLogConfiguration.parse(Data(plist.utf8)))
        #expect(configuration.endpoints == [.init(host: "logs.example", port: 9428)])
        #expect(configuration.password == "a&b")
        #expect(RemoteLogConfiguration.parse(Data()) == nil)
    }
}
#endif
