import CoreGraphics

@MainActor
protocol LibretroVideoSink: AnyObject {
    func libretroDidProduceFrame(
        data: UnsafeRawPointer?,
        width: UInt32,
        height: UInt32,
        pitch: Int,
        pixelFormat: LibretroABI.PixelFormat
    )

    /// The shape, width / height, the picture should be shown in.
    func libretroDidChangeDisplayAspectRatio(_ ratio: CGFloat)
}
