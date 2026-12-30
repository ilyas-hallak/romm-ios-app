import Foundation
import Network
import os

/// Speaks just enough Selkies on this machine to let a player connect.
nonisolated final class SelkiesTestServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "SelkiesTestServer")
    private let greets: Bool
    private let onConnected: @Sendable (SelkiesTestServer) -> Void
    private var connection: NWConnection?
    private let texts = OSAllocatedUnfairLock(initialState: [String]())

    var receivedTexts: [String] { texts.withLock { $0 } }

    /// - Parameter onConnected: Called once the player answered the greeting,
    ///   on the server's queue. Closing earlier can lose the reason on the way.
    init(greets: Bool = true, onConnected: @escaping @Sendable (SelkiesTestServer) -> Void = { _ in }) throws {
        self.greets = greets
        self.onConnected = onConnected
        let webSocket = NWProtocolWebSocket.Options()
        webSocket.setClientRequestHandler(queue) { protocols, _ in
            NWProtocolWebSocket.Response(status: .accept, subprotocol: protocols.first)
        }
        let parameters = NWParameters.tcp
        parameters.defaultProtocolStack.applicationProtocols.insert(webSocket, at: 0)
        listener = try NWListener(using: parameters)
    }

    /// The address of the running server.
    func start() async throws -> URL {
        listener.newConnectionHandler = { [weak self] in self?.accept($0) }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready: listener.stateUpdateHandler = nil; continuation.resume()
                case .failed(let error): listener.stateUpdateHandler = nil; continuation.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
        return URL(string: "http://localhost:\(listener.port!.rawValue)/")!
    }

    func stop() {
        listener.cancel()
        queue.async { self.connection?.cancel() }
    }

    func send(_ text: String) {
        send(Data(text.utf8), metadata: NWProtocolWebSocket.Metadata(opcode: .text))
    }

    func close(code: UInt16) {
        let metadata = NWProtocolWebSocket.Metadata(opcode: .close)
        metadata.closeCode = .privateCode(code)
        send(Data(), metadata: metadata)
    }

    private func accept(_ connection: NWConnection) {
        self.connection = connection
        connection.stateUpdateHandler = { [weak self] state in
            guard let self, case .ready = state else { return }
            if self.greets { self.send("MODE websockets") }
        }
        receiveNext(on: connection)
        connection.start(queue: queue)
    }

    private func receiveNext(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, _, _, error in
            guard let self, error == nil, let data else { return }
            let text = String(decoding: data, as: UTF8.self)
            self.texts.withLock { $0.append(text) }
            if text == "_stats,1" { self.onConnected(self) }
            self.receiveNext(on: connection)
        }
    }

    private func send(_ data: Data, metadata: NWProtocolWebSocket.Metadata) {
        let context = NWConnection.ContentContext(identifier: "test", metadata: [metadata])
        connection?.send(content: data, contentContext: context, completion: .idempotent)
    }
}
