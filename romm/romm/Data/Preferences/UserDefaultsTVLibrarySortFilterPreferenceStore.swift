import Foundation

/// Stores the chosen sort and filter per platform id, so switching between platforms on the
/// Apple TV keeps each one's own selection instead of sharing a single global preference.
final class UserDefaultsTVLibrarySortFilterPreferenceStore: PTVLibrarySortFilterPreferenceRepository {
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    func sortOption(forPlatformId platformId: Int) -> TVLibrarySortOption {
        guard let raw = userDefaults.string(forKey: sortKey(platformId)),
              let option = TVLibrarySortOption(rawValue: raw) else {
            return .nameAscending
        }
        return option
    }

    func setSortOption(_ option: TVLibrarySortOption, forPlatformId platformId: Int) {
        userDefaults.set(option.rawValue, forKey: sortKey(platformId))
    }

    func filterOptions(forPlatformId platformId: Int) -> TVLibraryFilterOptions {
        guard let data = userDefaults.data(forKey: filterKey(platformId)),
              let options = try? JSONDecoder().decode(TVLibraryFilterOptions.self, from: data) else {
            return .none
        }
        return options
    }

    func setFilterOptions(_ options: TVLibraryFilterOptions, forPlatformId platformId: Int) {
        guard let data = try? JSONEncoder().encode(options) else { return }
        userDefaults.set(data, forKey: filterKey(platformId))
    }

    private func sortKey(_ platformId: Int) -> String {
        "tvLibrarySortOption_\(platformId)"
    }

    private func filterKey(_ platformId: Int) -> String {
        "tvLibraryFilterOptions_\(platformId)"
    }
}
