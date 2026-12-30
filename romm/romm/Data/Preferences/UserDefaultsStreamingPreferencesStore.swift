import Foundation

final class UserDefaultsStreamingPreferencesStore: PStreamingPreferences {
    private enum Key {
        static let isEnabled = "streaming.isEnabled"
        static let quality = "streaming.quality"
        static let showsStatistics = "streaming.showsStatistics"
        static let keepsLogs = "streaming.keepsLogs"
        static func frameRate(_ romId: Int) -> String { "streaming.frameRate.\(romId)" }
    }

    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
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
        StreamFrameRate(rawValue: userDefaults.integer(forKey: Key.frameRate(romId)))
    }

    func setFrameRate(_ frameRate: StreamFrameRate, forRomId romId: Int) {
        userDefaults.set(frameRate.rawValue, forKey: Key.frameRate(romId))
    }
}
