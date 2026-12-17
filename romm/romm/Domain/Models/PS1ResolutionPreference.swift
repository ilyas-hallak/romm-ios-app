import Foundation

/// Whether PS1 renders at twice its native internal resolution, remembered per
/// ROM, default 1x. A later global default (Package C) only needs a fallback
/// in front of this store, the call site stays the same.
protocol PPS1ResolutionPreference: AnyObject {
    func isEnhanced(forRomId romId: Int) -> Bool
    func setEnhanced(_ enhanced: Bool, forRomId romId: Int)
}
