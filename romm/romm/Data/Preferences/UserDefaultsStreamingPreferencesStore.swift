import Foundation

final class UserDefaultsStreamingPreferencesStore: PStreamingPreferences {
    private enum Key {
        static let isEnabled = "streaming.isEnabled"
        static let quality = "streaming.quality"
        static let showsStatistics = "streaming.showsStatistics"
        static let keepsLogs = "streaming.keepsLogs"
        /// Another server uses the same ids for other games.
        static func frameRate(_ romId: Int, server: String?) -> String { "streaming.frameRate.\(server ?? "").\(romId)" }
    }

    private let userDefaults: UserDefaults

    private let serverURL: () -> String?

    init(userDefaults: UserDefaults = .standard, serverURL: @escaping () -> String?) {
        self.serverURL = serverURL
        self.userDefaults = userDefaults
    }

    var isEnabled: Bool {
        get { userDefaults.bool(forKey: Key.isEnabled) }
        set { userDefaults.set(newValue, forKey: Key.isEnabled) }
    }

    var quality: StreamQuality {
        get { userDefaults.string(forKey: Key.quality).flatMap(StreamQuality.init) ?? .standard }
        set { userDefaults.set(newValue.rawValue, forKey: Key.quality) }
    }

    var showsStatistics: Bool {
        get { userDefaults.bool(forKey: Key.showsStatistics) }
        set { userDefaults.set(newValue, forKey: Key.showsStatistics) }
    }

    var keepsLogs: Bool {
        get { userDefaults.bool(forKey: Key.keepsLogs) }
        set { userDefaults.set(newValue, forKey: Key.keepsLogs) }
    }

    func frameRate(forRomId romId: Int) -> StreamFrameRate? {
        StreamFrameRate(rawValue: userDefaults.integer(forKey: Key.frameRate(romId, server: serverURL())))
    }

    func setFrameRate(_ frameRate: StreamFrameRate, forRomId romId: Int) {
        userDefaults.set(frameRate.rawValue, forKey: Key.frameRate(romId, server: serverURL()))
    }
}
