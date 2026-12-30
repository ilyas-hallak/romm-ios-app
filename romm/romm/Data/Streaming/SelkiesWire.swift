import Foundation

// The part of the Selkies WebSocket protocol the app speaks. Checked against
// Selkies 2.3.0 and 2.3.1, `crates/selkies/src/ws/protocol.rs`.

nonisolated enum SelkiesVideoCodec: UInt8 {
    case h264 = 1
    case h265 = 5
}

nonisolated struct SelkiesVideoFrame: Equatable {
    let id: UInt16
    /// The frame this one predicts from, its own id when it needs none or the
    /// encoder does not say.
    let referenceId: UInt16
    let codec: SelkiesVideoCodec
    let isKeyFrame: Bool
    let width: Int
    let height: Int
    /// Annex-B, parameter sets included on key frames.
    let payload: Data
}

nonisolated enum SelkiesBinaryMessage: Equatable {
    case video(SelkiesVideoFrame)
    /// Opus packets in play order.
    case audio([Data])
}

/// Reads the binary messages. Keeps the last audio timestamp, because a packet
/// can repeat earlier ones as redundancy and each must play once.
nonisolated struct SelkiesBinaryParser {
    private static let videoHeaderLength = 12
    private static let quietFlag: UInt8 = 0x80
    /// Redundancy reaches back less than this, so it means the count started over.
    private static let samplesPerSecond: Int32 = 48_000

    private var lastAudioTimestamp: UInt32?

    /// Whether it carries a picture, also one `parse` cannot read.
    static func isPicture(_ data: Data) -> Bool { data.first == 0x03 || data.first == 0x04 }

    /// Returns nil for message types the app does not use and for broken ones.
    mutating func parse(_ data: Data) -> SelkiesBinaryMessage? {
        // Re-based, so offsets below count from zero even for a slice.
        let data = data.startIndex == 0 ? data : Data(data)
        switch data.first {
        case 0x01: return parseAudio(data).map(SelkiesBinaryMessage.audio)
        case 0x04: return Self.parseVideo(data).map(SelkiesBinaryMessage.video)
        default: return nil
        }
    }

    private static func parseVideo(_ data: Data) -> SelkiesVideoFrame? {
        guard data.count > videoHeaderLength, let codec = SelkiesVideoCodec(rawValue: data[1] >> 4) else { return nil }
        // Full-frame encoders always start at row 0, only JPEG sends stripes.
        guard data.bigEndianUInt16(at: 4) == 0 else { return nil }
        return SelkiesVideoFrame(
            id: data.bigEndianUInt16(at: 2),
            referenceId: data.bigEndianUInt16(at: 10),
            codec: codec,
            isKeyFrame: data[1] & 0x0F == 1,
            width: Int(data.bigEndianUInt16(at: 6)),
            height: Int(data.bigEndianUInt16(at: 8)),
            payload: data.subdata(in: videoHeaderLength..<data.count)
        )
    }

    private mutating func parseAudio(_ data: Data) -> [Data]? {
        // Two bytes alone only mark the start of silence.
        guard data.count > 2 else { return [] }
        let redundantCount = Int(data[1] & ~Self.quietFlag)
        guard redundantCount > 0 else {
            lastAudioTimestamp = nil
            return [data.subdata(in: 2..<data.count)]
        }

        let headersEnd = 6 + redundantCount * 4 + 1
        guard data.count >= headersEnd else { return nil }
        let timestamp = UInt32(data.bigEndianUInt16(at: 2)) << 16 | UInt32(data.bigEndianUInt16(at: 4))

        var blocks: [(timestamp: UInt32, payload: Data)] = []
        var position = headersEnd
        for index in 0..<redundantCount {
            let header = 6 + index * 4
            let field = UInt32(data[header + 1]) << 16 | UInt32(data.bigEndianUInt16(at: header + 2))
            let length = Int(field & 0x3FF)
            guard position + length <= data.count else { return nil }
            blocks.append((timestamp &- (field >> 10), data.subdata(in: position..<position + length)))
            position += length
        }
        blocks.append((timestamp, data.subdata(in: position..<data.count)))

        guard var last = lastAudioTimestamp, Int32(bitPattern: timestamp &- last) > -Self.samplesPerSecond else {
            lastAudioTimestamp = timestamp
            return [blocks[blocks.count - 1].payload]
        }
        var fresh: [Data] = []
        for block in blocks where Int32(bitPattern: block.timestamp &- last) > 0 {
            fresh.append(block.payload)
            last = block.timestamp
        }
        lastAudioTimestamp = last
        return fresh
    }
}

nonisolated enum SelkiesTextMessage: Equatable {
    case modeWebSockets
    case serverSettings
    case pipelineResetting
    /// The server ended the connection on purpose, reconnecting would not help.
    case killed
    case pingAnswer(Int)
    case statistics(SelkiesServerStatistics)
    case other

    init(_ text: String) {
        if text == "MODE websockets" {
            self = .modeWebSockets
        } else if text.hasPrefix("PIPELINE_RESETTING ") {
            self = .pipelineResetting
        } else if text.hasPrefix("KILL ") {
            self = .killed
        } else if text.hasPrefix("_sent,"), let number = Int(text.dropFirst(6)) {
            self = .pingAnswer(number)
        } else if text.hasPrefix("{"), let message = try? JSONDecoder().decode(TypedMessage.self, from: Data(text.utf8)) {
            switch message.type {
            case "server_settings": self = .serverSettings
            case "stream_stats": self = message.stats.map(SelkiesTextMessage.statistics) ?? .other
            default: self = .other
            }
        } else {
            self = .other
        }
    }

    private struct TypedMessage: Decodable {
        let type: String
        let stats: SelkiesServerStatistics?
    }
}

/// What the server measures about itself, sent about once a second on request.
nonisolated struct SelkiesServerStatistics: Decodable, Equatable {
    let encoded_fps: Double?
    let encode_ms: Double?
    let pipeline_ms: Double?
}

nonisolated enum SelkiesCommand {
    case settings(SelkiesStreamSettings)
    case startAudio
    case requestKeyFrame
    case requestStatistics
    case ping(Int)
    /// `heldMilliseconds` is how long the client sat on the frame id, so the
    /// server does not count that as network time.
    case acknowledge(frameId: UInt16, heldMilliseconds: Int, sentAt: Date, receivedBytes: Int)
    case pad(StreamPadMessage, slot: Int)

    var text: String {
        switch self {
        case .settings(let settings): return "SETTINGS," + Self.settingsJSON(settings)
        case .startAudio: return "START_AUDIO"
        case .requestKeyFrame: return "REQUEST_KEYFRAME"
        case .requestStatistics: return "_stats,1"
        case .ping(let number): return "_sent,\(number)"
        case let .acknowledge(frameId, heldMilliseconds, sentAt, receivedBytes):
            let milliseconds = String(format: "%.1f", sentAt.timeIntervalSince1970 * 1000)
            return "CLIENT_FRAME_ACK \(frameId) \(heldMilliseconds) \(milliseconds) \(receivedBytes)"
        case let .pad(message, slot): return Self.text(of: message, slot: slot)
        }
    }

    private static func text(of message: StreamPadMessage, slot: Int) -> String {
        switch message {
        case .connected(let name):
            let latin = name.data(using: .isoLatin1, allowLossyConversion: true) ?? Data("Gamepad".utf8)
            return "js,c,\(slot),\(latin.base64EncodedString()),4,17"
        case .disconnected: return "js,d,\(slot)"
        case let .button(button, value): return "js,b,\(slot),\(button),\(value)"
        case let .axis(axis, value): return "js,a,\(slot),\(axis),\(value)"
        case .heartbeat: return "js,h,\(slot)"
        }
    }

    private struct Settings: Encodable {
        let displayId = "primary"
        let manual_resolution = true
        let manual_width: Int
        let manual_height: Int
        let framerate: Int
        /// In kilobits per second.
        let video_bitrate: Int
        let encoder = "h264enc"
        let video_fullcolor = false
        let video_10bit = false
        let scaling_dpi = 96
        /// Repeats earlier packets against loss, which TCP already rules out.
        let audioRedundancy = false
    }

    private static func settingsJSON(_ wanted: SelkiesStreamSettings) -> String {
        let settings = Settings(
            manual_width: wanted.width,
            manual_height: wanted.height,
            framerate: wanted.framesPerSecond,
            video_bitrate: wanted.kilobitsPerSecond
        )
        guard let json = try? JSONEncoder().encode(settings) else { return "{}" }
        return String(decoding: json, as: UTF8.self)
    }
}

/// Where the video socket of a room is, and the token that opens it.
nonisolated struct SelkiesEndpoint: Equatable {
    let socketURL: URL
    private let token: StreamToken?

    init?(room: StreamRoom) {
        guard var components = URLComponents(url: room.address, resolvingAgainstBaseURL: true) else { return nil }
        switch components.scheme?.lowercased() {
        case "https": components.scheme = "wss"
        case "http": components.scheme = "ws"
        default: return nil
        }
        let base = components.path.hasSuffix("/") ? components.path : components.path + "/"
        components.path = base + "stream/api/websockets"
        components.query = nil
        guard components.host != nil, let url = components.url else { return nil }
        socketURL = url
        token = room.token
    }

    /// The token goes in the handshake rather than the URL, so no proxy logs it.
    var subprotocols: [String] {
        guard let token else { return ["selkies"] }
        let encoded = Data(token.value.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return ["selkies", "selkies.token.\(encoded)"]
    }
}

nonisolated private extension Data {
    func bigEndianUInt16(at offset: Int) -> UInt16 {
        UInt16(self[offset]) << 8 | UInt16(self[offset + 1])
    }
}
