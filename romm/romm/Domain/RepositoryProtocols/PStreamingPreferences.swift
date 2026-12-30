import Foundation

protocol PStreamingPreferences: AnyObject {
    /// Off until the player turns streaming on.
    var isEnabled: Bool { get set }
    var quality: StreamQuality { get set }
    var showsStatistics: Bool { get set }
    /// Writes numbers about every stream to a file, to find out why one stutters.
    var keepsLogs: Bool { get set }
    /// `nil` until the player picks one for this game.
    func frameRate(forRomId romId: Int) -> StreamFrameRate?
    func setFrameRate(_ frameRate: StreamFrameRate, forRomId romId: Int)
}
