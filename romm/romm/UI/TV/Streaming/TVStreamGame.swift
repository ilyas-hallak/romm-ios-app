import Foundation

/// What the stream screen has to know about a game.
struct TVStreamGame: Identifiable, Equatable {
    let romId: Int
    let name: String
    let coverURL: URL?
    let platformSlug: String?
    /// The rate it most likely runs at, the player can pick the other one.
    let expectedFrameRate: StreamFrameRate

    var id: Int { romId }
    /// Some PS2 games only accept a pad after its Analog button was pressed.
    static func hasAnalogButton(platformSlug: String?) -> Bool { platformSlug?.lowercased() == "ps2" }
}

extension TVStreamGame {
    init(rom: Rom) {
        self.init(
            romId: rom.id,
            name: rom.name,
            coverURL: rom.detailCoverURL.flatMap(URL.init),
            platformSlug: rom.platformSlug,
            expectedFrameRate: .expected(
                platform: rom.platformSlug ?? "", regions: rom.regions, fileName: rom.fileName ?? rom.name
            )
        )
    }
}
