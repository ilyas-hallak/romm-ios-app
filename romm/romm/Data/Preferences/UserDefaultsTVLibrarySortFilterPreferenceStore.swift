import Foundation

/// Stores the chosen sort and filter per library source (a platform or a collection), so each
/// one on the Apple TV keeps its own selection instead of sharing a single global preference.
final class UserDefaultsTVLibrarySortFilterPreferenceStore: PTVLibrarySortFilterPreferenceRepository {
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    func sortOption(forKey key: String) -> TVLibrarySortOption {
        guard let raw = userDefaults.string(forKey: sortKey(key)),
              let option = TVLibrarySortOption(rawValue: raw) else {
            return .nameAscending
        }
        return option
    }

    func setSortOption(_ option: TVLibrarySortOption, forKey key: String) {
        userDefaults.set(option.rawValue, forKey: sortKey(key))
    }

    func filterOptions(forKey key: String) -> TVLibraryFilterOptions {
        guard let data = userDefaults.data(forKey: filterKey(key)),
              let options = try? JSONDecoder().decode(TVLibraryFilterOptions.self, from: data) else {
            return .none
        }
        return options
    }

    func setFilterOptions(_ options: TVLibraryFilterOptions, forKey key: String) {
        guard let data = try? JSONEncoder().encode(options) else { return }
        userDefaults.set(data, forKey: filterKey(key))
    }

    private func sortKey(_ key: String) -> String {
        "tvLibrarySortOption_\(key)"
    }

    private func filterKey(_ key: String) -> String {
        "tvLibraryFilterOptions_\(key)"
    }
}
