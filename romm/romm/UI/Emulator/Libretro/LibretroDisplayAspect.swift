import CoreGraphics

/// The shape the libretro picture is shown in, width / height.
enum LibretroDisplayAspect {
    /// The shape the core means its picture to have. Cores with non-square
    /// pixels (PlayStation, PC Engine, Master System, Game Gear) say so in
    /// `aspect_ratio`, the raw framebuffer would come out squashed or
    /// stretched. Zero or less means square pixels: the base size, then the
    /// frame itself (see `retro_game_geometry` in libretro.h).
    static func ratio(geometry: LibretroABI.GameGeometry, frameWidth: UInt32, frameHeight: UInt32) -> CGFloat? {
        let reported = CGFloat(geometry.aspect_ratio)
        if reported.isFinite, reported > 0 {
            return reported
        }
        if geometry.base_width > 0, geometry.base_height > 0 {
            return CGFloat(geometry.base_width) / CGFloat(geometry.base_height)
        }
        if frameWidth > 0, frameHeight > 0 {
            return CGFloat(frameWidth) / CGFloat(frameHeight)
        }
        return nil
    }

    /// The shape the video view is held to. The aspect ratio preference only
    /// exists for PlayStation, where "Full width" leaves it to the core.
    static func displayRatio(core: LibretroCore, preference: LibretroAspectRatio, coreRatio: CGFloat?) -> CGFloat? {
        if core == .pcsxRearmed, let preferred = preference.ratio {
            return preferred
        }
        return coreRatio
    }
}
