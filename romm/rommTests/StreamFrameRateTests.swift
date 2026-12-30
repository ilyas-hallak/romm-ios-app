import Foundation
import Testing
@testable import romm

struct StreamFrameRateTests {
    @Test(arguments: [
        ([], "Tony Hawk's Underground (Europe) (En,Fr).iso", StreamFrameRate.fifty),
        (["Europe"], "game.iso", .fifty),
        ([], "Game (Germany).chd", .fifty),
        ([], "Game (Norway).iso", .fifty),
        ([], "Game (USA, Europe).chd", .sixty),
        ([], "Game (Europe, Canada).iso", .sixty),
        (["USA"], "game.iso", .sixty),
        ([], "Game (Japan).iso", .sixty),
        ([], "Europe Racing.iso", .sixty),
        ([], "game.iso", .sixty),
    ])
    func followsTheRegion(regions: [String], fileName: String, expected: StreamFrameRate) {
        #expect(StreamFrameRate.expected(platform: "ps2", regions: regions, fileName: fileName) == expected)
    }

    @Test func onlySystemsWithAPalModelRunAtFifty() {
        #expect(StreamFrameRate.expected(platform: "psx", regions: ["Europe"], fileName: "") == .fifty)
        #expect(StreamFrameRate.expected(platform: "PS2", regions: ["Europe"], fileName: "") == .fifty)
        #expect(StreamFrameRate.expected(platform: "psp", regions: ["Europe"], fileName: "") == .sixty)
    }

    @Test func asksTheServerForRateAndBitrate() throws {
        let text = SelkiesCommand.settings(
            SelkiesStreamSettings(width: 1280, height: 720, framesPerSecond: 50, kilobitsPerSecond: 6000)
        ).text
        let json = try #require(text.split(separator: ",", maxSplits: 1).last)
        let settings = try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(settings["framerate"] as? Int == 50)
        #expect(settings["video_bitrate"] as? Int == 6000)
        #expect(settings["manual_height"] as? Int == 720)
    }
}
