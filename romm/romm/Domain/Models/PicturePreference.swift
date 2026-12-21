import Foundation

/// How a 2D game's picture is scaled up to the TV.
enum PictureMode: String, Sendable {
    /// Whole-number prescale, the rest smoothed, so every source pixel ends
    /// up equally wide.
    case sharp
    /// Plain nearest-neighbour stretch, the picture before #410.
    case classic
}

/// The picture mode, remembered per ROM, default sharp.
protocol PPicturePreference: AnyObject {
    func mode(forRomId romId: Int) -> PictureMode
    func setMode(_ mode: PictureMode, forRomId romId: Int)
}
