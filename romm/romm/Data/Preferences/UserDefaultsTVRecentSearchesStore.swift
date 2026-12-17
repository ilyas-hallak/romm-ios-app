import Foundation

final class UserDefaultsTVRecentSearchesStore: PTVRecentSearchesStore {
    private let key = "tv.search.recentTerms"
    private let limit = 8
    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    var recentTerms: [String] {
        userDefaults.stringArray(forKey: key) ?? []
    }

    func record(_ term: String) {
        let trimmed = term.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        var terms = recentTerms
        terms.removeAll { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        terms.insert(trimmed, at: 0)
        userDefaults.set(Array(terms.prefix(limit)), forKey: key)
    }

    func clear() {
        userDefaults.removeObject(forKey: key)
    }
}
