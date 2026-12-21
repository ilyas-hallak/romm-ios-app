import Metal
import Testing
@testable import romm

/// The shader unpacks every pixel format itself, so a swapped channel or a
/// wrong shift would only show as wrong colours on screen. These render known
/// pixels and read the result back.
@MainActor
struct LibretroMetalRendererTests {

    private struct BGRA: Equatable {
        let b, g, r: UInt8
    }

    private let red = BGRA(b: 0, g: 0, r: 255)
    private let green = BGRA(b: 0, g: 255, r: 0)
    private let blue = BGRA(b: 255, g: 0, r: 0)

    @Test func rgb565() throws {
        let pixels = try render([UInt16(0xF800), 0x07E0, 0x001F], pixelFormat: .rgb565)
        #expect(pixels == [red, green, blue])
    }

    @Test func rgb1555() throws {
        let pixels = try render([UInt16(0x7C00), 0x03E0, 0x001F], pixelFormat: .rgb1555)
        #expect(pixels == [red, green, blue])
    }

    @Test func xrgb8888IgnoresTheUnusedByte() throws {
        let pixels = try render([UInt32(0xAAFF0000), 0x0000FF00, 0x000000FF], pixelFormat: .xrgb8888)
        #expect(pixels == [red, green, blue])
    }

    /// The HW render readback, R,G,B,A in memory order.
    @Test func rgba8888() throws {
        let pixels = try render([UInt8(255), 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255], pixelFormat: .rgba8888, width: 3)
        #expect(pixels == [red, green, blue])
    }

    /// Cores often hand over rows longer than the picture, the padding must
    /// not shift the next row.
    @Test func honoursThePitch() throws {
        let rows: [UInt16] = [0xF800, 0xFFFF, 0x001F, 0xFFFF]
        let pixels = try render(rows, pixelFormat: .rgb565, width: 1, height: 2, pitch: 4)
        #expect(pixels == [red, blue])
    }

    /// The snapshot for a save state is taken after the core has already
    /// moved on, so the renderer has to keep its own copy of the last frame.
    @Test func keepsItsOwnCopyOfTheLastFrame() throws {
        let renderer = try #require(LibretroMetalRenderer())
        var source: [UInt16] = [0xF800]
        let target = try makeTarget(device: renderer.device, width: 1, height: 1)
        source.withUnsafeBytes { bytes in
            let frame = LibretroFrame(data: bytes.baseAddress!, width: 1, height: 1, pitch: 2, pixelFormat: .rgb565)
            renderer.draw(frame, into: target)?.waitUntilCompleted()
        }
        source[0] = 0x001F

        let last = try #require(renderer.lastFrame)
        #expect(last.data.load(as: UInt16.self) == 0xF800)
        #expect(last.makeImage() != nil)
    }

    // MARK: - Sharp bilinear

    /// At a whole-number factor there is nothing left to smooth, every source
    /// pixel becomes an equally wide block of its own colour.
    @Test func sharpKeepsPixelsCleanAtAWholeFactor() throws {
        let pixels = try renderSharp([UInt16(0xF800), 0x001F], targetWidth: 8)
        #expect(pixels == Array(repeating: red, count: 4) + Array(repeating: blue, count: 4))
    }

    /// 2 to 5 pixels prescales by 2, only the one output pixel on the seam
    /// mixes the two colours, the rest stays pure.
    @Test func sharpBlendsOnlyAtTheSeam() throws {
        let pixels = try renderSharp([UInt16(0xF800), 0x001F], targetWidth: 5)
        #expect(Array(pixels[0..<2]) == [red, red])
        #expect(Array(pixels[3..<5]) == [blue, blue])
        let seam = pixels[2]
        #expect(seam.g == 0)
        #expect((100...155).contains(Int(seam.r)))
        #expect((100...155).contains(Int(seam.b)))
    }

    /// The core can switch resolution mid game, the cached source texture
    /// has to follow.
    @Test func sharpFollowsAResolutionChange() throws {
        let renderer = try #require(LibretroMetalRenderer())
        _ = try renderSharp([UInt16(0xF800), 0x001F], targetWidth: 4, renderer: renderer)
        let pixels = try renderSharp([UInt16(0x001F), 0x07E0, 0xF800], targetWidth: 3, renderer: renderer)
        #expect(pixels == [blue, green, red])
    }

    // MARK: - Zero-copy HW passthrough

    /// The zero-copy path hands `drawHW` an already-BGRA8 texture (the shared
    /// IOSurface) instead of a CPU buffer, so there is no byte layout to
    /// unpack here, just a direct sample.
    @Test func hwPassthroughSamplesSourceDirectly() throws {
        let renderer = try #require(LibretroMetalRenderer())
        let black = BGRA(b: 0, g: 0, r: 0)
        let source = try makeSourceTexture(
            device: renderer.device, pixels: [red, green, blue, black], width: 4, height: 1
        )
        let target = try makeTarget(device: renderer.device, width: 4, height: 1)
        let commandBuffer = renderer.drawHW(source, flipped: false, into: target)
        try #require(commandBuffer != nil)
        commandBuffer?.waitUntilCompleted()
        let pixels = try readBack(target, device: renderer.device)
        #expect(pixels == [red, green, blue, black])
    }

    /// `flipped` matches `hwRenderBottomLeftOrigin()`: when the core did not
    /// already compensate for GL's bottom-up framebuffer storage, row 0 of the
    /// shared texture is the bottom of the picture and has to be read in
    /// reverse, instead of paying for a CPU-side row flip.
    @Test func hwPassthroughFlipsRowsWhenFlipped() throws {
        let renderer = try #require(LibretroMetalRenderer())
        let source = try makeSourceTexture(device: renderer.device, pixels: [red, blue], width: 1, height: 2)
        let target = try makeTarget(device: renderer.device, width: 1, height: 2)
        let commandBuffer = renderer.drawHW(source, flipped: true, into: target)
        try #require(commandBuffer != nil)
        commandBuffer?.waitUntilCompleted()
        let pixels = try readBack(target, device: renderer.device)
        #expect(pixels == [blue, red])
    }

    // MARK: - Helpers

    private func makeSourceTexture(device: MTLDevice, pixels: [BGRA], width: Int, height: Int) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: LibretroMetalRenderer.targetPixelFormat, width: width, height: height, mipmapped: false
        )
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        let texture = try #require(device.makeTexture(descriptor: descriptor))
        var bytes: [UInt8] = []
        for pixel in pixels { bytes.append(contentsOf: [pixel.b, pixel.g, pixel.r, 255]) }
        bytes.withUnsafeBytes { raw in
            texture.replace(
                region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0,
                withBytes: raw.baseAddress!, bytesPerRow: width * 4
            )
        }
        return texture
    }

    private func render<Pixel>(
        _ pixels: [Pixel],
        pixelFormat: LibretroABI.PixelFormat,
        width: Int? = nil,
        height: Int = 1,
        pitch: Int? = nil
    ) throws -> [BGRA] {
        let renderer = try #require(LibretroMetalRenderer())
        let width = width ?? pixels.count / height
        let pitch = pitch ?? pixels.count * MemoryLayout<Pixel>.stride / height
        let target = try makeTarget(device: renderer.device, width: width, height: height)

        let commandBuffer = pixels.withUnsafeBytes { bytes in
            let frame = LibretroFrame(
                data: bytes.baseAddress!, width: width, height: height, pitch: pitch, pixelFormat: pixelFormat
            )
            return renderer.draw(frame, into: target)
        }
        try #require(commandBuffer != nil)
        commandBuffer?.waitUntilCompleted()
        return try readBack(target, device: renderer.device)
    }

    /// One row of RGB565 pixels, scaled to `targetWidth` x 1.
    private func renderSharp(
        _ pixels: [UInt16],
        targetWidth: Int,
        renderer: LibretroMetalRenderer? = nil
    ) throws -> [BGRA] {
        let renderer = try #require(renderer ?? LibretroMetalRenderer())
        let target = try makeTarget(device: renderer.device, width: targetWidth, height: 1)
        let commandBuffer = pixels.withUnsafeBytes { bytes in
            let frame = LibretroFrame(
                data: bytes.baseAddress!, width: pixels.count, height: 1, pitch: pixels.count * 2, pixelFormat: .rgb565
            )
            return renderer.drawSharp(frame, into: target)
        }
        try #require(commandBuffer != nil)
        commandBuffer?.waitUntilCompleted()
        return try readBack(target, device: renderer.device)
    }

    private func makeTarget(device: MTLDevice, width: Int, height: Int) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: LibretroMetalRenderer.targetPixelFormat, width: width, height: height, mipmapped: false
        )
        descriptor.usage = .renderTarget
        descriptor.storageMode = .private
        return try #require(device.makeTexture(descriptor: descriptor))
    }

    /// Copied out through a buffer, the simulator does not allow reading a
    /// texture directly.
    private func readBack(_ texture: MTLTexture, device: MTLDevice) throws -> [BGRA] {
        let bytesPerRow = texture.width * 4
        let buffer = try #require(device.makeBuffer(length: bytesPerRow * texture.height, options: .storageModeShared))
        let commandBuffer = try #require(device.makeCommandQueue()?.makeCommandBuffer())
        let blit = try #require(commandBuffer.makeBlitCommandEncoder())
        blit.copy(
            from: texture, sourceSlice: 0, sourceLevel: 0,
            sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
            sourceSize: MTLSize(width: texture.width, height: texture.height, depth: 1),
            to: buffer, destinationOffset: 0,
            destinationBytesPerRow: bytesPerRow, destinationBytesPerImage: bytesPerRow * texture.height
        )
        blit.endEncoding()
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()

        let bytes = buffer.contents().assumingMemoryBound(to: UInt8.self)
        return (0..<texture.width * texture.height).map { index in
            BGRA(b: bytes[index * 4], g: bytes[index * 4 + 1], r: bytes[index * 4 + 2])
        }
    }
}
