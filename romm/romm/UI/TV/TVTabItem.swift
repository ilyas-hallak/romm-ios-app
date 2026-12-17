//
//  TVTabItem.swift
//  romm-tv
//
//  One case per top tab, in the order they appear in the bar, so L1/R1 can
//  step through them without going through the tab bar's own focus.
//

enum TVTabItem: Int, CaseIterable, Hashable {
    case home, platforms, downloads, settings, search

    /// The tab `delta` steps left or right, or the same tab at either end:
    /// the bar doesn't wrap around.
    func stepped(by delta: Int) -> TVTabItem {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self) else { return self }
        let newIndex = index + delta
        guard all.indices.contains(newIndex) else { return self }
        return all[newIndex]
    }
}
