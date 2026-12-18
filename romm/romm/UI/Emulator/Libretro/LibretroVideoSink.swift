import CoreGraphics
import Metal

@MainActor
protocol LibretroVideoSink: AnyObject {
    func libretroDidProduceFrame(
        data: UnsafeRawPointer?,
        width: UInt32,
        height: UInt32,
        pitch: Int,
        pixelFormat: LibretroABI.PixelFormat
    )

    /// A HW-rendered frame that already lives in a Metal texture, shared with
    /// the core's GL framebuffer via IOSurface: no CPU copy on the way here.
    /// `flipped` matches `hwRenderBottomLeftOrigin()`.
    func libretroDidProduceHWFrame(texture: MTLTexture, flipped: Bool)

    /// The shape, width / height, the picture should be shown in.
    func libretroDidChangeDisplayAspectRatio(_ ratio: CGFloat)
}
