import Foundation
import Network
import Security
import Testing
@testable import romm

/// Runs the real player against a small server on this machine.
@Suite(.serialized, .timeLimit(.minutes(1)))
struct StreamPlayerTests {
    @Test func everyEventNamesItsPlayer() async throws {
        let server = try SelkiesTestServer()
        let (player, events) = try makePlayer(at: try await server.start())
        var iterator = events.makeAsyncIterator()

        player.start()
        #expect(await iterator.next() == StreamPlayerEvent(playerID: player.id, kind: .connected))
        player.stop()
        #expect(await iterator.next() == StreamPlayerEvent(playerID: player.id, kind: .closed(.requested)))
        server.stop()
    }

    @Test func givesUpWhenNoPictureArrives() async throws {
        let server = try SelkiesTestServer()
        let (player, events) = try makePlayer(at: try await server.start(), pictureTimeout: .milliseconds(200))
        player.start()
        #expect(await closure(in: events) == .noPicture)
        player.stop()
        server.stop()
    }

    /// Nothing arrives that would ask by itself, like on a still menu.
    @Test func keepsAskingForAPicture() async throws {
        let server = try SelkiesTestServer()
        let (player, _) = try makePlayer(at: try await server.start())
        player.start()
        while server.receivedTexts.filter({ $0 == SelkiesCommand.requestKeyFrame.text }).count < 2 {
            try await Task.sleep(for: .milliseconds(50))
        }
        player.stop()
        server.stop()
    }

    /// The test server never answers a ping.
    @Test func aLateAnswerIsNoLostConnectionWhileMessagesArrive() async throws {
        let server = try SelkiesTestServer()
        let (player, events) = try makePlayer(at: try await server.start())
        player.start()
        for _ in 0..<10 {
            try await Task.sleep(for: .milliseconds(500))
            server.send("anything")
        }
        player.stop()
        #expect(await closure(in: events) == .requested)
        server.stop()
    }

    @Test func givesUpWhenTheServerNeverGreets() async throws {
        let server = try SelkiesTestServer(greets: false)
        let (player, events) = try makePlayer(at: try await server.start(), greetingTimeout: .milliseconds(200))
        player.start()
        #expect(await closure(in: events) == .connectionLost)
        player.stop()
        server.stop()
    }

    @Test func onlyACertificateErrorBlamesTheCertificate() {
        #expect(SelkiesConnection.closure(for: .tls(errSSLUnknownRootCert)) == .untrustedCertificate)
        #expect(SelkiesConnection.closure(for: .tls(errSSLClosedAbort)) == .connectionLost)
        #expect(SelkiesConnection.closure(for: .posix(.ECONNRESET)) == .connectionLost)
    }

    @Test func tellsWhyTheServerClosed() async throws {
        #expect(try await closure { $0.close(code: 4001) } == .rejected)
        #expect(try await closure { $0.close(code: 4029) } == .connectionLost)
        #expect(try await closure { $0.send("KILL taken over") } == .endedByServer)
    }

    @Test func tellsWhenNobodyAnswers() async throws {
        let server = try SelkiesTestServer()
        let address = try await server.start()
        server.stop()
        let (player, events) = try makePlayer(at: address)
        player.start()
        #expect(await closure(in: events) == .connectionLost)
        player.stop()
    }

    @Test func refusesAPublicAddressWithoutEncryption() async throws {
        let (player, events) = try makePlayer(at: try #require(URL(string: "http://play.example/")))
        player.start()
        #expect(await closure(in: events) == .unencrypted)
        player.stop()
    }

    @Test func passesThePadOn() async throws {
        let server = try SelkiesTestServer()
        let (player, events) = try makePlayer(at: try await server.start())
        player.start()
        var iterator = events.makeAsyncIterator()
        _ = await iterator.next()

        player.send(.button(0, value: 1))
        while !server.receivedTexts.contains("js,b,0,0,1.0") { try await Task.sleep(for: .milliseconds(10)) }

        #expect(player.takeStatistics().inputs == 1)

        // The size is asked for once, and it is the right one.
        let settings = server.receivedTexts.filter { $0.hasPrefix("SETTINGS,") }
        #expect(settings.count == 1 && server.receivedTexts.first == settings.first)
        #expect(settings.first?.contains(#""manual_width":960"#) == true && settings.first?.contains(#""manual_height":540"#) == true)
        player.stop()
        server.stop()
    }

    // MARK: - Helpers

    private func closure(after action: @escaping @Sendable (SelkiesTestServer) -> Void) async throws -> StreamClosure? {
        let server = try SelkiesTestServer(onConnected: action)
        defer { server.stop() }
        let (player, events) = try makePlayer(at: try await server.start())
        defer { player.stop() }
        player.start()
        return await closure(in: events)
    }

    private func closure(in events: AsyncStream<StreamPlayerEvent>) async -> StreamClosure? {
        for await event in events {
            if case .closed(let closure) = event.kind { return closure }
        }
        return nil
    }

    private func makePlayer(
        at address: URL, greetingTimeout: Duration = .seconds(15), pictureTimeout: Duration = .seconds(30)
    ) throws -> (StreamPlayer, AsyncStream<StreamPlayerEvent>) {
        let endpoint = try #require(SelkiesEndpoint(room: StreamRoom(address: address, token: StreamToken(value: "t"))))
        let (events, continuation) = AsyncStream.makeStream(of: StreamPlayerEvent.self)
        let player = StreamPlayer(
            endpoint: endpoint, settings: SelkiesStreamSettings(width: 960, height: 540, framesPerSecond: 50), playsAudio: false,
            greetingTimeout: greetingTimeout, pictureTimeout: pictureTimeout,
            onPicture: { _ in }, onEvent: { continuation.yield($0) }
        )
        return (player, events)
    }
}
