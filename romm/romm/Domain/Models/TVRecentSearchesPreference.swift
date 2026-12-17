import Foundation

/// Search terms typed on the Apple TV search tab, newest first, offered back
/// as suggestions. Typing on a Siri Remote is slow, so repeating a past
/// search should take one click instead of retyping it.
protocol PTVRecentSearchesStore: AnyObject {
    var recentTerms: [String] { get }
    func record(_ term: String)
    func clear()
}
