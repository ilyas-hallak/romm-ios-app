import CoreGraphics

/// One video frame as the core hands it over. `data` belongs to the core and is
/// only valid until the next `retro_run`.
struct LibretroFrame {
    let data: UnsafeRawPointer
    let width: Int
    let height: Int
    let pitch: Int
    let pixelFormat: LibretroABI.PixelFormat

    var byteCount: Int { pitch * height }

    /// A `CGImage` with its own copy of the pixels, so it stays valid after the
    /// core moves on. Only for the occasional picture (a save state thumbnail,
    /// an external display), the screen itself is drawn with Metal.
    func makeImage() -> CGImage? {
        let (bitmapInfo, bitsPerComponent, bitsPerPixel) = Self.bitmapLayout(of: pixelFormat)
        guard let pixels = CFDataCreate(nil, data.assumingMemoryBound(to: UInt8.self), byteCount),
              let provider = CGDataProvider(data: pixels) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: bitsPerComponent,
            bitsPerPixel: bitsPerPixel,
            bytesPerRow: pitch,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo,
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    private static func bitmapLayout(
        of pixelFormat: LibretroABI.PixelFormat
    ) -> (CGBitmapInfo, bitsPerComponent: Int, bitsPerPixel: Int) {
        switch pixelFormat {
        case .rgb565:
            return (CGBitmapInfo(rawValue:
                CGImagePixelFormatInfo.RGB565.rawValue |
                CGImageByteOrderInfo.order16Little.rawValue |
                CGImageAlphaInfo.none.rawValue
            ), 5, 16)
        case .xrgb8888:
            return (CGBitmapInfo(rawValue:
                CGImageAlphaInfo.noneSkipFirst.rawValue |
                CGImageByteOrderInfo.order32Little.rawValue
            ), 8, 32)
        case .rgb1555:
            return (CGBitmapInfo(rawValue:
                CGImagePixelFormatInfo.RGB555.rawValue |
                CGImageByteOrderInfo.order16Little.rawValue |
                CGImageAlphaInfo.noneSkipFirst.rawValue
            ), 5, 16)
        case .rgba8888:
            // Bytes liegen in Speicherreihenfolge R,G,B,A vor (so liefert
            // glReadPixels GL_RGBA/GL_UNSIGNED_BYTE). Damit CoreGraphics genau
            // diese Reihenfolge liest: byteOrder32Big (Byte 0 = hoechstwertig,
            // also erste Komponente) + Alpha last. Das ergibt R,G,B,A ab Byte 0
            // und stellt den roten Testpuffer korrekt dar. Verifiziert am
            // roten-Bildschirm-Test (Meilenstein 1): jede andere Kombination
            // (order32Little / alpha first) kippt Rot nach Blau bzw. verschiebt
            // die Kanaele.
            return (CGBitmapInfo(rawValue:
                CGImageByteOrderInfo.order32Big.rawValue |
                CGImageAlphaInfo.premultipliedLast.rawValue
            ), 8, 32)
        }
    }
}
