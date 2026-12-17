import Foundation

protocol PTVLibrarySortFilterPreferenceRepository {
    func sortOption(forPlatformId platformId: Int) -> TVLibrarySortOption
    func setSortOption(_ option: TVLibrarySortOption, forPlatformId platformId: Int)
    func filterOptions(forPlatformId platformId: Int) -> TVLibraryFilterOptions
    func setFilterOptions(_ options: TVLibraryFilterOptions, forPlatformId platformId: Int)
}
