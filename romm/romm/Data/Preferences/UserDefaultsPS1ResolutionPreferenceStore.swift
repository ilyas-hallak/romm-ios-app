import Foundation

final class UserDefaultsPS1ResolutionPreferenceStore: PPS1ResolutionPreference {
    private let key = "libretro.ps1.enhancedResolution"
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    func isEnhanced(forRomId romId: Int) -> Bool {
        values[String(romId)] ?? false
    }

    func setEnhanced(_ enhanced: Bool, forRomId romId: Int) {
        var values = values
        values[String(romId)] = enhanced
        userDefaults.set(values, forKey: key)
    }

    private var values: [String: Bool] {
        userDefaults.dictionary(forKey: key) as? [String: Bool] ?? [:]
    }
}
