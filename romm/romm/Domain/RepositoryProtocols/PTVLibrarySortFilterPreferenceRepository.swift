import Foundation

protocol PTVLibrarySortFilterPreferenceRepository {
    func sortOption(forKey key: String) -> TVLibrarySortOption
    func setSortOption(_ option: TVLibrarySortOption, forKey key: String)
    func filterOptions(forKey key: String) -> TVLibraryFilterOptions
    func setFilterOptions(_ options: TVLibraryFilterOptions, forKey key: String)
}
