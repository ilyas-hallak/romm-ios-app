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

    /// The CPU fills one buffer while the GPU may still read the others.
    private static let maxFramesInFlight = 3

    static let targetPixelFormat = MTLPixelFormat.bgra8Unorm

    let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let hwPassthroughPipeline: MTLRenderPipelineState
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

        self.device = device
        self.commandQueue = commandQueue
        self.pipeline = pipeline
        self.hwPassthroughPipeline = hwPipeline
    }

    /// Draws `frame` into `target`, which has to be exactly as large as the
    /// frame, and presents `drawable` once the GPU is done. Returns `nil` when
    /// the frame was dropped.
    @discardableResult
    func draw(_ frame: LibretroFrame, into target: MTLTexture, presenting drawable: MTLDrawable? = nil) -> MTLCommandBuffer? {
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

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            framesInFlight.signal()
            return nil
        }
        var layout = FrameLayout(pitch: UInt32(frame.pitch), pixelFormat: UInt32(frame.pixelFormat.rawValue))
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBuffer(buffer, offset: 0, index: 0)
        encoder.setFragmentBytes(&layout, length: MemoryLayout<FrameLayout>.stride, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        if let drawable { commandBuffer.present(drawable) }
        let framesInFlight = framesInFlight
        commandBuffer.addCompletedHandler { _ in framesInFlight.signal() }
        commandBuffer.commit()

        lastFrame = LibretroFrame(
            data: UnsafeRawPointer(buffer.contents()), width: frame.width, height: frame.height,
            pitch: frame.pitch, pixelFormat: frame.pixelFormat
        )
        return commandBuffer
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
