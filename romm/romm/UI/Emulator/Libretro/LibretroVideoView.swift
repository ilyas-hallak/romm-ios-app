import UIKit
import QuartzCore
import Metal

/// Shows the core's frames, drawn with Metal (see `LibretroMetalRenderer`).
final class LibretroVideoView: UIView, LibretroVideoSink {

    override class var layerClass: AnyClass { CAMetalLayer.self }

    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    /// `nil` only without a Metal device, which no supported device lacks.
    private let renderer = LibretroMetalRenderer()

    #if os(iOS)
    /// Second layer that receives the same frame, used to paint an external
    /// display (AirPlay or wired). Costs one `CGImage` per frame, but only while
    /// a display is attached.
    weak var mirrorLayer: CALayer?

    /// Told about every frame that reaches the mirror layer. Injected so a test
    /// can watch that without an external display.
    private let diagnostics: PExternalDisplayDiagnostics

    /// The path UIKit takes, `UIView()` included, so the default has to live here
    /// rather than on the designated initialiser below.
    override convenience init(frame: CGRect) {
        self.init(frame: frame, diagnostics: DefaultDependencyFactory.shared.externalDisplayDiagnostics)
    }

    init(frame: CGRect, diagnostics: PExternalDisplayDiagnostics) {
        self.diagnostics = diagnostics
        super.init(frame: frame)
        configureLayer()
    }
    #else
    override init(frame: CGRect) {
        super.init(frame: frame)
        configureLayer()
    }
    #endif

    private func configureLayer() {
        backgroundColor = .black
        metalLayer.device = renderer?.device
        metalLayer.pixelFormat = LibretroMetalRenderer.targetPixelFormat
        metalLayer.framebufferOnly = true
        layer.magnificationFilter = .nearest
        layer.contentsGravity = .resizeAspect
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    #if os(tvOS)
    /// Lets the player hold focus, see `LibretroGameViewController.preferredFocusEnvironments`.
    override var canBecomeFocused: Bool { true }
    #endif

    /// The shape the core wants its picture in, `nil` until the first frame.
    private(set) var displayAspectRatio: CGFloat?
    /// Lets the owner resize this view to the new shape.
    var onDisplayAspectRatioChange: (() -> Void)?

    func libretroDidChangeDisplayAspectRatio(_ ratio: CGFloat) {
        displayAspectRatio = ratio
        // The owner now holds this view to the picture's shape, so the frame
        // is stretched into it instead of keeping the framebuffer's pixels square.
        layer.contentsGravity = .resize
        onDisplayAspectRatioChange?()
    }

    func libretroDidProduceFrame(
        data: UnsafeRawPointer?,
        width: UInt32,
        height: UInt32,
        pitch: Int,
        pixelFormat: LibretroABI.PixelFormat
    ) {
        guard let data = data, width > 0, height > 0 else { return }
        let frame = LibretroFrame(
            data: data, width: Int(width), height: Int(height), pitch: pitch, pixelFormat: pixelFormat
        )
        draw(frame)
        #if os(iOS)
        if let mirrorLayer, let image = frame.makeImage() {
            mirror(image)
        }
        #endif
    }

    func libretroDidProduceHWFrame(texture: MTLTexture, flipped: Bool) {
        drawHW(texture, flipped: flipped)
        #if os(iOS)
        // Only paid for while a display is mirrored, same as the CPU path:
        // the zero-copy frame itself never leaves the GPU otherwise.
        if mirrorLayer != nil, let image = LibretroFrontend.shared.readBackLastHWFrame()?.makeImage() {
            mirror(image)
        }
        #endif
    }

    #if os(iOS)
    private func mirror(_ image: CGImage) {
        // Our own layer backs a view, which suppresses implicit animations.
        // The external one may not, and then Core Animation cross fades every
        // assigned frame into the previous one over a quarter of a second.
        // `ExternalDisplayContentView` already refuses those actions, this
        // keeps it true for any other layer handed in here.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mirrorLayer?.contents = image
        CATransaction.commit()
        diagnostics.externalFrameRendered()
    }
    #endif

    /// How a CPU frame is scaled up. Only the tvOS session switches to `.sharp`,
    /// for the 2D cores; HW-rendered frames always keep the classic path.
    var pictureMode = PictureMode.classic {
        didSet {
            guard pictureMode != oldValue, let lastFrame = renderer?.lastFrame else { return }
            // Shows the change behind the pause menu instead of on the next frame.
            draw(lastFrame)
        }
    }

    private func draw(_ frame: LibretroFrame) {
        switch pictureMode {
        case .classic: drawClassic(frame)
        case .sharp: drawSharp(frame)
        }
    }

    /// Renders at the frame's own size and leaves the scaling to Core Animation,
    /// as before with `contents`, so gravity and the nearest filter still apply.
    private func drawClassic(_ frame: LibretroFrame) {
        guard let renderer else { return }
        let size = CGSize(width: frame.width, height: frame.height)
        if metalLayer.drawableSize != size {
            metalLayer.drawableSize = size
        }
        guard let drawable = metalLayer.nextDrawable() else { return }
        renderer.draw(frame, into: drawable.texture, presenting: drawable)
    }

    /// Renders at the size the picture covers on screen, so Core Animation has
    /// nothing left to scale and the renderer does it with sharp bilinear.
    private func drawSharp(_ frame: LibretroFrame) {
        guard let renderer else { return }
        let source = CGSize(width: frame.width, height: frame.height)
        let size = LibretroSharpScaling.targetSize(
            bounds: bounds.size,
            // Not `contentScaleFactor`, which stays 1 for a Metal layer and
            // would leave Core Animation to double the picture again.
            scale: traitCollection.displayScale,
            aspectRatio: displayAspectRatio ?? source.width / source.height,
            source: source
        )
        if metalLayer.drawableSize != size {
            metalLayer.drawableSize = size
        }
        guard let drawable = metalLayer.nextDrawable() else { return }
        renderer.drawSharp(frame, into: drawable.texture, presenting: drawable)
    }

    private func drawHW(_ texture: MTLTexture, flipped: Bool) {
        guard let renderer else { return }
        let size = CGSize(width: texture.width, height: texture.height)
        if metalLayer.drawableSize != size {
            metalLayer.drawableSize = size
        }
        guard let drawable = metalLayer.nextDrawable() else { return }
        renderer.drawHW(texture, flipped: flipped, into: drawable.texture, presenting: drawable)
    }

    func snapshot() -> UIImage? {
        if let image = renderer?.lastFrame?.makeImage() {
            return UIImage(cgImage: image)
        }
        guard let image = LibretroFrontend.shared.readBackLastHWFrame()?.makeImage() else { return nil }
        return UIImage(cgImage: image)
    }
}
