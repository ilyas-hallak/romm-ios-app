import Foundation
import Network

nonisolated struct SelkiesStreamSettings: Sendable {
    // No defaults, the server would switch to them and back.
    let width: Int
    let height: Int
    let framesPerSecond: Int
    var kilobitsPerSecond = 8000
}

/// The one WebSocket a stream runs over: picture and sound in, controller out.
///
/// Built on Network.framework rather than `URLSessionWebSocketTask`, because
/// only here Nagle's algorithm can be turned off, and that would hold back
/// small controller messages.
nonisolated final class SelkiesConnection: @unchecked Sendable {
    static let tickInterval = Duration.milliseconds(50)
    /// A dropped network says nothing by itself, TCP would wait for minutes.
    /// In ticks, which do not pass while the app is suspended.
    private static let answerTimeoutTicks = 60
    private static let keyFrameInterval = Duration.milliseconds(500)
    private static let goodbyeTimeout = DispatchTimeInterval.seconds(1)

    /// All callbacks arrive on `queue`.
    var onVideo: ((SelkiesVideoFrame) -> Void)?
    var onAudio: ((Data) -> Void)?
    /// A message with a picture came in, readable or not.
    var onPictureMessage: (() -> Void)?
    /// Every `tickInterval` while connected, but not while the app is suspended.
    var onTick: (() -> Void)?
    var onReset: (() -> Void)?
    var onStatistics: ((SelkiesServerStatistics) -> Void)?
    var onRoundTrip: ((Duration) -> Void)?
    /// How long the server went without hearing which frame arrived last.
    var onAcknowledge: ((Duration) -> Void)?
    var onEvent: ((StreamPlayerEvent.Kind) -> Void)?

    let queue = DispatchQueue(label: "romm.streaming.connection", qos: .userInteractive)

    private let connection: NWConnection
    private let settings: SelkiesStreamSettings
    private let wantsAudio: Bool
    private let isAllowed: Bool
    private let greetingTimeout: Duration
    private var parser = SelkiesBinaryParser()
    private var timer: DispatchSourceTimer?
    private var isReady = false
    private var isGreeted = false
    private var isClosed = false

    private var receivedBytes = 0
    private var lastFrame: (id: UInt16, at: ContinuousClock.Instant)?
    private var lastAcknowledged: (id: UInt16, at: ContinuousClock.Instant)?
    private var lastKeyFrameRequest: ContinuousClock.Instant?
    private var laterKeyFrameRequest: DispatchWorkItem?
    private var pendingPing: (number: Int, at: ContinuousClock.Instant, tick: Int)?
    private var pingNumber = 0
    private var ticks = 0
    /// The tick of the last message of any kind.
    private var lastMessageTick = 0

    init(
        endpoint: SelkiesEndpoint, settings: SelkiesStreamSettings, wantsAudio: Bool,
        trustPolicy: PServerTrustPolicy, greetingTimeout: Duration
    ) {
        self.greetingTimeout = greetingTimeout
        self.settings = settings
        self.wantsAudio = wantsAudio

        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 10
        let webSocket = NWProtocolWebSocket.Options()
        webSocket.autoReplyPing = true
        webSocket.maximumMessageSize = 16 * 1024 * 1024
        webSocket.setSubprotocols(endpoint.subprotocols)
        let isSecure = endpoint.socketURL.scheme == "wss"
        let host = endpoint.socketURL.host() ?? ""
        isAllowed = isSecure || trustPolicy.allowsUnencryptedConnection(host: host)
        let tls = isSecure ? Self.tlsOptions(acceptsAnyCertificate: trustPolicy.acceptsSelfSignedCertificate(host: host)) : nil
        let parameters = NWParameters(tls: tls, tcp: tcp)
        parameters.serviceClass = .interactiveVideo
        parameters.defaultProtocolStack.applicationProtocols.insert(webSocket, at: 0)
        connection = NWConnection(to: .url(endpoint.socketURL), using: parameters)
    }

    /// Without a block of its own the system checks the certificate as always.
    private static func tlsOptions(acceptsAnyCertificate: Bool) -> NWProtocolTLS.Options {
        let options = NWProtocolTLS.Options()
        if acceptsAnyCertificate {
            sec_protocol_options_set_verify_block(
                options.securityProtocolOptions, { _, _, complete in complete(true) }, .global(qos: .userInteractive)
            )
        }
        return options
    }

    deinit { connection.cancel() }

    func start() {
        guard isAllowed else { return close(.unencrypted) }
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.isReady = true
                self?.receiveNext()
            // Waiting means the attempt failed and only a changed network would
            // help, or the player's answer to the system's question.
            case .waiting where self?.isLocalNetworkDenied == true: break
            case .waiting(let error), .failed(let error):
                self?.isReady = false
                self?.finish(Self.closure(for: error))
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + greetingTimeout / .seconds(1)) { [weak self] in
            guard let self, !self.isGreeted else { return }
            self.finish(self.isLocalNetworkDenied ? .localNetworkDenied : .connectionLost)
        }
    }

    /// Also true while the system still asks.
    private var isLocalNetworkDenied: Bool {
        connection.currentPath?.unsatisfiedReason == .localNetworkDenied
    }

    func close(_ closure: StreamClosure) {
        queue.async { self.finish(closure) }
    }

    func send(_ command: SelkiesCommand) {
        let context = NWConnection.ContentContext(
            identifier: "text", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)]
        )
        connection.send(content: Data(command.text.utf8), contentContext: context, completion: .idempotent)
    }

    /// Asks at most twice a second, the server ignores more anyway. On `queue`.
    func requestKeyFrame() {
        guard laterKeyFrameRequest == nil, !isClosed else { return }
        let pause = lastKeyFrameRequest.map { Self.keyFrameInterval - (.now - $0) } ?? .zero
        guard pause > .zero else {
            lastKeyFrameRequest = .now
            return send(.requestKeyFrame)
        }
        // On a still picture no further frame would come to ask again for.
        let request = DispatchWorkItem { [weak self] in
            self?.laterKeyFrameRequest = nil
            self?.requestKeyFrame()
        }
        laterKeyFrameRequest = request
        queue.asyncAfter(deadline: .now() + pause / .seconds(1), execute: request)
    }

    private func dropLaterKeyFrameRequest() {
        laterKeyFrameRequest?.cancel()
        laterKeyFrameRequest = nil
    }

    private func receiveNext() {
        connection.receiveMessage { [weak self] data, context, _, error in
            guard let self, !self.isClosed else { return }
            if let error { return self.finish(Self.closure(for: error)) }
            self.lastMessageTick = self.ticks
            let metadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            switch metadata?.opcode {
            case .binary: self.handleBinary(data ?? Data())
            case .text: self.handleText(String(decoding: data ?? Data(), as: UTF8.self))
            case .close: return self.finish(Self.closure(for: metadata?.closeCode))
            case nil: return self.finish(.connectionLost)
            default: break
            }
            if !self.isClosed { self.receiveNext() }
        }
    }

    private func handleBinary(_ data: Data) {
        receivedBytes += data.count
        if SelkiesBinaryParser.isPicture(data) { onPictureMessage?() }
        switch parser.parse(data) {
        case .video(let frame):
            lastFrame = (frame.id, .now)
            if frame.isKeyFrame { dropLaterKeyFrameRequest() }
            onVideo?(frame)
        case .audio(let packets):
            packets.forEach { onAudio?($0) }
        case nil: break
        }
    }

    private func handleText(_ text: String) {
        switch SelkiesTextMessage(text) {
        case .modeWebSockets:
            isGreeted = true
            send(.settings(settings))
            send(.requestStatistics)
            startTimer()
            onEvent?(.connected)
        case .serverSettings:
            if wantsAudio { send(.startAudio) }
        case .pipelineResetting:
            lastFrame = nil
            lastAcknowledged = nil
            parser = SelkiesBinaryParser()
            onReset?()
        case .killed: finish(.endedByServer)
        case .statistics(let statistics): onStatistics?(statistics)
        case .pingAnswer(let number):
            guard let pendingPing, pendingPing.number == number else { return }
            onRoundTrip?(.now - pendingPing.at)
            self.pendingPing = nil
        case .other: break
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: Self.tickInterval / .seconds(1), leeway: .milliseconds(5))
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
    }

    private func tick() {
        onTick?()
        guard !isClosed else { return }
        acknowledgeLastFrame()
        ticks += 1
        if let pendingPing {
            // On a slow network the answer waits behind pictures that still arrive.
            if ticks - max(pendingPing.tick, lastMessageTick) > Self.answerTimeoutTicks { finish(.connectionLost) }
            return
        }
        guard ticks % 20 == 0 else { return }
        pingNumber += 1
        pendingPing = (pingNumber, .now, ticks)
        send(.ping(pingNumber))
    }

    /// The server slows down when these stop, and takes four seconds without
    /// one as a stalled client. So an unchanged id is repeated once a second,
    /// and on every tick for a second after a frame arrived.
    private func acknowledgeLastFrame() {
        guard let lastFrame else { return }
        let now = ContinuousClock.now
        if let lastAcknowledged, lastAcknowledged.id == lastFrame.id,
           now - lastAcknowledged.at < .seconds(1), now - lastFrame.at >= .seconds(1) { return }
        let held = Int((now - lastFrame.at) / .milliseconds(1))
        send(.acknowledge(frameId: lastFrame.id, heldMilliseconds: held, sentAt: Date(), receivedBytes: receivedBytes))
        if let lastAcknowledged { onAcknowledge?(now - lastAcknowledged.at) }
        lastAcknowledged = (lastFrame.id, now)
    }

    private func finish(_ closure: StreamClosure) {
        guard !isClosed else { return }
        isClosed = true
        timer?.cancel()
        timer = nil
        dropLaterKeyFrameRequest()
        if isReady { sayGoodbye() } else { connection.cancel() }
        onEvent?(.closed(closure))
    }

    /// Otherwise the server keeps the seat for a reconnect. Over a dead network
    /// it never gets out, so the connection does not wait for it forever.
    private func sayGoodbye() {
        let context = NWConnection.ContentContext(
            identifier: "close", metadata: [NWProtocolWebSocket.Metadata(opcode: .close)]
        )
        connection.send(content: nil, contentContext: context, completion: .contentProcessed { _ in self.connection.cancel() })
        queue.asyncAfter(deadline: .now() + Self.goodbyeTimeout) { self.connection.cancel() }
    }

    /// Other TLS errors are ordinary drops, for example when a proxy restarts.
    private static let certificateErrors: Set<OSStatus> = [
        errSSLBadCert, errSSLXCertChainInvalid, errSSLUnknownRootCert, errSSLNoRootCert, errSSLCertExpired,
        errSSLCertNotYetValid, errSSLHostNameMismatch, errSSLPeerBadCert, errSSLPeerCertExpired, errSSLPeerUnknownCA,
    ]

    static func closure(for error: NWError) -> StreamClosure {
        if case .tls(let status) = error, certificateErrors.contains(status) { return .untrustedCertificate }
        return .connectionLost
    }

    /// Any other code can go away by itself, like 4029 for reconnecting too quickly.
    private static func closure(for code: NWProtocolWebSocket.CloseCode?) -> StreamClosure {
        if case .privateCode(4001) = code { return .rejected }
        return .connectionLost
    }
}
