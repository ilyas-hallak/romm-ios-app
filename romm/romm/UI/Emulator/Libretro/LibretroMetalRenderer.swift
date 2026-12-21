import Metal

/// Draws libretro frames with Metal.
///
/// Replaces handing Core Animation a `CGImage` per frame, which it had to copy
/// and convert (there is no GPU format for 0RGB1555) during the main thread's
/// commit. Here a frame costs one copy into a buffer the GPU reads as is, the
/// unpacking happens in `LibretroVideoShader`.
@MainActor
final class LibretroMetalRenderer {

    /// Matches `FrameLayout` in `LibretroVideoShader`.
    private struct FrameLayout {
        var pitch: UInt32
        var pixelFormat: UInt32
    }

    /// Matches `SharpLayout` in `LibretroVideoShader`.
    private struct SharpLayout {
        var sourceSize: SIMD2<Float>
        var targetSize: SIMD2<Float>
        var prescale: SIMD2<Float>
    }

    /// The CPU fills one buffer while the GPU may still read the others.
    private static let maxFramesInFlight = 3

    static let targetPixelFormat = MTLPixelFormat.bgra8Unorm

    let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let hwPassthroughPipeline: MTLRenderPipelineState
    private let sharpPipeline: MTLRenderPipelineState
    private var sharpSource: MTLTexture?
    private let framesInFlight = DispatchSemaphore(value: maxFramesInFlight)
    private var buffers: [MTLBuffer] = []
    private var nextBuffer = 0

    /// The last frame drawn, pointing into a buffer that stays untouched for
    /// the next two frames.
    private(set) var lastFrame: LibretroFrame?

    init?(device: MTLDevice? = MTLCreateSystemDefaultDevice()) {
        guard let device,
              let commandQueue = device.makeCommandQueue(),
              let library = try? device.makeLibrary(source: LibretroVideoShader.source, options: nil) else { return nil }
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "libretroVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "libretroFragment")
        descriptor.colorAttachments[0].pixelFormat = Self.targetPixelFormat
        guard let pipeline = try? device.makeRenderPipelineState(descriptor: descriptor) else { return nil }

        let hwDescriptor = MTLRenderPipelineDescriptor()
        hwDescriptor.vertexFunction = library.makeFunction(name: "libretroHWVertex")
        hwDescriptor.fragmentFunction = library.makeFunction(name: "libretroHWFragment")
        hwDescriptor.colorAttachments[0].pixelFormat = Self.targetPixelFormat
        guard let hwPipeline = try? device.makeRenderPipelineState(descriptor: hwDescriptor) else { return nil }

        let sharpDescriptor = MTLRenderPipelineDescriptor()
        sharpDescriptor.vertexFunction = library.makeFunction(name: "libretroHWVertex")
        sharpDescriptor.fragmentFunction = library.makeFunction(name: "libretroSharpFragment")
        sharpDescriptor.colorAttachments[0].pixelFormat = Self.targetPixelFormat
        guard let sharpPipeline = try? device.makeRenderPipelineState(descriptor: sharpDescriptor) else { return nil }

        self.device = device
        self.commandQueue = commandQueue
        self.pipeline = pipeline
        self.hwPassthroughPipeline = hwPipeline
        self.sharpPipeline = sharpPipeline
    }

    /// Draws `frame` into `target`, which has to be exactly as large as the
    /// frame, and presents `drawable` once the GPU is done. Returns `nil` when
    /// the frame was dropped.
    @discardableResult
    func draw(_ frame: LibretroFrame, into target: MTLTexture, presenting drawable: MTLDrawable? = nil) -> MTLCommandBuffer? {
        render(frame, presenting: drawable, signpostName: "classic") { commandBuffer, buffer in
            encodeUnpack(frame, from: buffer, into: target, on: commandBuffer)
        }
    }

    /// Draws `frame` scaled to `target` of any size with sharp bilinear: first
    /// unpacked 1:1 into a texture, then sampled from there (see
    /// `libretroSharpFragment`). Returns `nil` when the frame was dropped.
    @discardableResult
    func drawSharp(_ frame: LibretroFrame, into target: MTLTexture, presenting drawable: MTLDrawable? = nil) -> MTLCommandBuffer? {
        render(frame, presenting: drawable, signpostName: "sharp") { commandBuffer, buffer in
            guard let source = sourceTexture(width: frame.width, height: frame.height),
                  encodeUnpack(frame, from: buffer, into: source, on: commandBuffer) else { return false }
            return encodeSharp(source, into: target, on: commandBuffer)
        }
    }

    /// Copies `frame` into the next ring buffer, lets `encode` fill the command
    /// buffer and commits it.
    private func render(
        _ frame: LibretroFrame,
        presenting drawable: MTLDrawable?,
        signpostName: String,
        encode: (MTLCommandBuffer, MTLBuffer) -> Bool
    ) -> MTLCommandBuffer? {
        // Dropped rather than waited for: with every buffer still on the GPU
        // the core is catching up several frames in one refresh, and only the
        // last of them reaches the screen anyway. Waiting would stall the
        // main thread right inside that burst.
        guard framesInFlight.wait(timeout: .now()) == .success else { return nil }
        guard let buffer = takeBuffer(byteCount: frame.byteCount),
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            framesInFlight.signal()
            return nil
        }
        buffer.contents().copyMemory(from: frame.data, byteCount: frame.byteCount)

        guard encode(commandBuffer, buffer) else {
            framesInFlight.signal()
            return nil
        }

        if let drawable { commandBuffer.present(drawable) }
        let framesInFlight = framesInFlight
        commandBuffer.addCompletedHandler { commandBuffer in
            framesInFlight.signal()
            let microseconds = Int((commandBuffer.gpuEndTime - commandBuffer.gpuStartTime) * 1_000_000)
            LibretroSignposts.frame.emitEvent("videoGPU", "\(signpostName, privacy: .public) \(microseconds) us")
        }
        commandBuffer.commit()

        lastFrame = LibretroFrame(
            data: UnsafeRawPointer(buffer.contents()), width: frame.width, height: frame.height,
            pitch: frame.pitch, pixelFormat: frame.pixelFormat
        )
        return commandBuffer
    }

    private func encodeUnpack(
        _ frame: LibretroFrame,
        from buffer: MTLBuffer,
        into target: MTLTexture,
        on commandBuffer: MTLCommandBuffer
    ) -> Bool {
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: Self.pass(into: target)) else { return false }
        var layout = FrameLayout(pitch: UInt32(frame.pitch), pixelFormat: UInt32(frame.pixelFormat.rawValue))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBuffer(buffer, offset: 0, index: 0)
        encoder.setFragmentBytes(&layout, length: MemoryLayout<FrameLayout>.stride, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        return true
    }

    private func encodeSharp(_ source: MTLTexture, into target: MTLTexture, on commandBuffer: MTLCommandBuffer) -> Bool {
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: Self.pass(into: target)) else { return false }
        var layout = SharpLayout(
            sourceSize: SIMD2(Float(source.width), Float(source.height)),
            targetSize: SIMD2(Float(target.width), Float(target.height)),
            prescale: SIMD2(
                Float(LibretroSharpScaling.prescale(source: source.width, target: target.width)),
                Float(LibretroSharpScaling.prescale(source: source.height, target: target.height))
            )
        )
        encoder.setRenderPipelineState(sharpPipeline)
        encoder.setFragmentTexture(source, index: 0)
        encoder.setFragmentBytes(&layout, length: MemoryLayout<SharpLayout>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        return true
    }

    private static func pass(into target: MTLTexture) -> MTLRenderPassDescriptor {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        return pass
    }

    /// The frame unpacked at its own size for the sharp pass, rebuilt only when
    /// the core changes resolution. Reusing it across frames in flight is safe,
    /// Metal orders the write of one frame after the read of the previous one.
    private func sourceTexture(width: Int, height: Int) -> MTLTexture? {
        if let sharpSource, sharpSource.width == width, sharpSource.height == height {
            return sharpSource
        }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Self.targetPixelFormat, width: width, height: height, mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        sharpSource = device.makeTexture(descriptor: descriptor)
        return sharpSource
    }

    /// Draws a HW-rendered `texture` straight into `target`, no CPU copy: the
    /// texture already sits in `targetPixelFormat`, shared with the core's GL
    /// framebuffer via IOSurface (see `LibretroHWRender.mm`'s zero-copy path).
    /// Unlike `draw(_:into:presenting:)` this needs no `framesInFlight` guard:
    /// the zero-copy target's own buffer rotation already keeps GL from
    /// overwriting a buffer Metal is still reading.
    @discardableResult
    func drawHW(_ texture: MTLTexture, flipped: Bool, into target: MTLTexture, presenting drawable: MTLDrawable? = nil) -> MTLCommandBuffer? {
        guard let commandBuffer = commandQueue.makeCommandBuffer() else { return nil }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }

        var flippedFlag: UInt32 = flipped ? 1 : 0
        encoder.setRenderPipelineState(hwPassthroughPipeline)
        encoder.setFragmentTexture(texture, index: 0)
        encoder.setFragmentBytes(&flippedFlag, length: MemoryLayout<UInt32>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        if let drawable { commandBuffer.present(drawable) }
        commandBuffer.commit()
        return commandBuffer
    }

    /// The next buffer of the ring, grown when the core switches to a larger
    /// resolution. Safe to overwrite: `framesInFlight` guarantees the GPU is
    /// done with it.
    private func takeBuffer(byteCount: Int) -> MTLBuffer? {
        defer { nextBuffer = (nextBuffer + 1) % Self.maxFramesInFlight }
        if nextBuffer < buffers.count, buffers[nextBuffer].length >= byteCount {
            return buffers[nextBuffer]
        }
        guard let buffer = device.makeBuffer(length: byteCount, options: .storageModeShared) else { return nil }
        if nextBuffer < buffers.count {
            buffers[nextBuffer] = buffer
        } else {
            buffers.append(buffer)
        }
        return buffer
    }
}
