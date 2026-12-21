import Foundation

final class UserDefaultsPicturePreferenceStore: PPicturePreference {
    private let key = "libretro.pictureMode"
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    func mode(forRomId romId: Int) -> PictureMode {
        values[String(romId)].flatMap(PictureMode.init(rawValue:)) ?? .sharp
    }

    func setMode(_ mode: PictureMode, forRomId romId: Int) {
        var values = values
        values[String(romId)] = mode.rawValue
        userDefaults.set(values, forKey: key)
    }

    private var values: [String: String] {
        userDefaults.dictionary(forKey: key) as? [String: String] ?? [:]
    }
}
