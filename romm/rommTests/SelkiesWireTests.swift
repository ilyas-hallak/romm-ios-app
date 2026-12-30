import Foundation
import Testing
@testable import romm

struct SelkiesWireTests {
    // MARK: - Video

    @Test func readsAVideoFrame() throws {
        var parser = SelkiesBinaryParser()
        let data = Data([0x04, 0x11, 0x01, 0x02, 0, 0, 0x07, 0x80, 0x04, 0x38, 0x01, 0x01, 0xAA, 0xBB])

        let frame = SelkiesVideoFrame(
            id: 0x0102, referenceId: 0x0101, codec: .h264, isKeyFrame: true,
            width: 1920, height: 1080, payload: Data([0xAA, 0xBB])
        )
        #expect(parser.parse(data) == .video(frame))
    }

    @Test(arguments: [
        Data(),
        Data([0x04, 0x11, 0, 1]),
        Data([0x04, 0x41, 0, 1, 0, 0, 0, 1, 0, 1, 0, 1, 0xAA]),
        Data([0x03, 0, 0, 1, 0, 0, 0xFF]),
    ])
    func ignoresWhatItCannotRead(data: Data) {
        var parser = SelkiesBinaryParser()
        #expect(parser.parse(data) == nil)
    }

    // MARK: - Audio

    @Test func readsPlainAudioAndSilence() {
        var parser = SelkiesBinaryParser()
        #expect(parser.parse(Data([0x01, 0x00, 7, 8])) == .audio([Data([7, 8])]))
        #expect(parser.parse(Data([0x01, 0x80])) == .audio([]))
    }

    @Test func playsEachRedundantBlockOnce() {
        var parser = SelkiesBinaryParser()
        #expect(parser.parse(redundantAudio(timestamp: 960, earlier: 1, current: 2)) == .audio([Data([2])]))
        // Block 3 was lost, its copy in the next packet stands in for it.
        #expect(parser.parse(redundantAudio(timestamp: 2880, earlier: 3, current: 4)) == .audio([Data([3]), Data([4])]))
        #expect(parser.parse(redundantAudio(timestamp: 3840, earlier: 4, current: 5)) == .audio([Data([5])]))
    }

    @Test func soundGoesOnWhenTheServerStartsCountingOver() {
        var parser = SelkiesBinaryParser()
        _ = parser.parse(redundantAudio(timestamp: 50_000_000, earlier: 1, current: 2))
        #expect(parser.parse(redundantAudio(timestamp: 960, earlier: 3, current: 4)) == .audio([Data([4])]))
    }

    @Test func audioTimestampMayWrap() {
        var parser = SelkiesBinaryParser()
        _ = parser.parse(redundantAudio(timestamp: .max - 100, earlier: 1, current: 2))
        #expect(parser.parse(redundantAudio(timestamp: 859, earlier: 2, current: 3)) == .audio([Data([3])]))
    }

    @Test func rejectsAudioWithAnImpossibleLength() {
        var parser = SelkiesBinaryParser()
        #expect(parser.parse(Data([0x01, 1, 0, 0, 0, 0, 0, 0, 0x03, 0xFF, 0, 1])) == nil)
    }

    /// One redundant block, 960 samples older than the current one.
    private func redundantAudio(timestamp: UInt32, earlier: UInt8, current: UInt8) -> Data {
        let time = withUnsafeBytes(of: timestamp.bigEndian, Array.init)
        let field = UInt32(960) << 10 | 1
        let header = [0x80, UInt8(field >> 16 & 0xFF), UInt8(field >> 8 & 0xFF), UInt8(field & 0xFF)]
        return Data([0x01, 1] + time + header + [0, earlier, current])
    }

    // MARK: - Text

    @Test func readsTextMessages() {
        #expect(SelkiesTextMessage("MODE websockets") == .modeWebSockets)
        #expect(SelkiesTextMessage(#"{"type":"server_settings","settings":{}}"#) == .serverSettings)
        #expect(SelkiesTextMessage("PIPELINE_RESETTING primary") == .pipelineResetting)
        #expect(SelkiesTextMessage("KILL taken over") == .killed)
        #expect(SelkiesTextMessage("_sent,12") == .pingAnswer(12))
        #expect(SelkiesTextMessage("cursor,{}") == .other)
        #expect(SelkiesTextMessage(#"{"type":"stream_stats","stats":{"encoded_fps":59.9}}"#)
            == .statistics(SelkiesServerStatistics(encoded_fps: 59.9, encode_ms: nil, pipeline_ms: nil)))
    }

    @Test func writesCommands() {
        #expect(SelkiesCommand.pad(.button(7, value: 0.75), slot: 0).text == "js,b,0,7,0.75")
        #expect(SelkiesCommand.pad(.axis(1, value: -1), slot: 0).text == "js,a,0,1,-1.0")
        #expect(SelkiesCommand.pad(.connected(name: "Pad"), slot: 0).text == "js,c,0,UGFk,4,17")
        #expect(SelkiesCommand.pad(.disconnected, slot: 0).text == "js,d,0")
        #expect(SelkiesCommand.pad(.heartbeat, slot: 0).text == "js,h,0")
        let acknowledge = SelkiesCommand.acknowledge(
            frameId: 9, heldMilliseconds: 12, sentAt: Date(timeIntervalSince1970: 1.5), receivedBytes: 100
        )
        #expect(acknowledge.text == "CLIENT_FRAME_ACK 9 12 1500.0 100")
    }

    // MARK: - Endpoint

    @Test func keepsTheTokenOutOfTheSocketURL() throws {
        let address = try #require(URL(string: "https://play.example/streaming/?path=abc"))
        let endpoint = try #require(SelkiesEndpoint(room: StreamRoom(address: address, token: StreamToken(value: "a/b"))))
        #expect(endpoint.socketURL.absoluteString == "wss://play.example/streaming/stream/api/websockets")
        #expect(endpoint.subprotocols == ["selkies", "selkies.token.YS9i"])
    }

    @Test func refusesOtherSchemes() throws {
        #expect(SelkiesEndpoint(room: StreamRoom(address: try #require(URL(string: "file:///streaming/")), token: nil)) == nil)
    }

    // MARK: - Annex-B

    @Test func splitsUnitsAtBothStartCodes() {
        let data = Data([0, 0, 0, 1, 0x67, 1, 0, 0, 0, 1, 0x68, 2, 0, 0, 1, 0x65, 0, 0, 3, 9])
        let units = AnnexB.units(in: data)
        #expect(units == [Data([0x67, 1]), Data([0x68, 2]), Data([0x65, 0, 0, 3, 9])])
        #expect(units.map { AnnexB.isParameterSet($0, codec: .h264) } == [true, true, false])
        #expect(AnnexB.lengthPrefixed([Data([0x65, 9])]) == Data([0, 0, 0, 2, 0x65, 9]))
    }

    @Test func readsTheLengthOfAnOpusPacket() {
        #expect(StreamAudioPlayer.frameCount(of: Data([0xFC])) == 960)
        #expect(StreamAudioPlayer.frameCount(of: Data([0xF4])) == 480)
        #expect(StreamAudioPlayer.frameCount(of: Data([0xFF, 0x03])) == 2880)
        #expect(StreamAudioPlayer.frameCount(of: Data()) == nil)
    }

    // MARK: - Controller

    @Test func sendsOnlyWhatChanged() {
        var state = StreamPadState.neutral
        state.buttons[0] = 1
        state.axes[1] = -0.5
        #expect(state.messages(since: .neutral) == [.button(0, value: 1), .axis(1, value: -0.5)])
        #expect(state.messages(since: state).isEmpty)
        #expect(StreamPadState.neutral.messages(since: state) == [.button(0, value: 0), .axis(1, value: 0)])
    }
}
