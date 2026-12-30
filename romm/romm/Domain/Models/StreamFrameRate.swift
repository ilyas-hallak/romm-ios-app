import Foundation

/// How many pictures a second a stream asks the server for. A 50 Hz game sent
/// at 60 repeats every fifth picture, which shows as stutter.
nonisolated enum StreamFrameRate: Int, Sendable {
    case fifty = 50
    case sixty = 60

    var other: StreamFrameRate { self == .fifty ? .sixty : .fifty }

    /// Everything else, like handhelds and HD consoles, runs at 60 everywhere.
    private static let palPlatforms: Set<String> = [
        "nes", "snes", "n64", "ngc", "wii", "sms", "genesis", "genesis-slash-megadrive", "megadrive", "segacd",
        "sega32", "saturn", "dc", "dreamcast", "ps", "psx", "ps2", "xbox",
    ]
    private static let palRegions: Set<String> = [
        "europe", "germany", "france", "spain", "italy", "uk", "united kingdom", "netherlands", "sweden",
        "scandinavia", "australia", "russia", "poland", "portugal", "norway", "denmark", "finland", "greece",
        "austria", "belgium", "ireland", "england", "holland", "switzerland", "new zealand",
    ]
    private static let otherRegions: Set<String> = [
        "usa", "north america", "japan", "korea", "world", "brazil", "asia", "canada", "taiwan", "mexico",
    ]

    /// The rate a game most likely runs at: 50 for one that was only sold in
    /// PAL regions, on a system with a PAL model. A guess, some of them can also run at 60.
    static func expected(platform: String, regions: [String], fileName: String) -> StreamFrameRate {
        guard palPlatforms.contains(platform.lowercased()) else { return .sixty }
        let tags = fileName.split(separator: "(").dropFirst()
            .compactMap { $0.split(separator: ")").first }
            .flatMap { $0.split(separator: ",") }
            .map { $0.trimmingCharacters(in: .whitespaces) }
        let names = Set((regions + tags).map { $0.lowercased() })
        return !names.isDisjoint(with: palRegions) && names.isDisjoint(with: otherRegions) ? .fifty : .sixty
    }
}
