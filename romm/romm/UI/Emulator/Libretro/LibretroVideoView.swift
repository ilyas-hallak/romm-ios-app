import UIKit
import QuartzCore
import Metal
import os

/// Shows the core's frames, drawn with Metal (see `LibretroMetalRenderer`).
final class LibretroVideoView: UIView, LibretroVideoSink {

    override class var layerClass: AnyClass { CAMetalLayer.self }

    private var metalLayer: CAMetalLayer { layer as! CAMetalLayer }

    /// `nil` only without a Metal device, which no supported device lacks.
    private let renderer = LibretroMetalRenderer()

    /// Set once by `LibretroSession.start()`, purely for the log line below.
    var coreIdentifier = "?"

    /// Read on the device with
    /// `log stream --level info --predicate 'category == "Video"'`.
    private static let log = os.Logger(subsystem: Bundle.main.bundleIdentifier ?? "romm", category: "Video")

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
            guard pictureMode != oldValue else { return }
            guard let lastFrame = renderer?.lastFrame else {
                // Nothing to redraw immediately; the new mode only takes effect
                // once the next frame reaches `draw(_:)` below.
                Self.log.info("""
                    picture mode changed to \(self.pictureMode.rawValue, privacy: .public), \
                    no frame yet to redraw
                    """)
                return
            }
            // Shows the change behind the pause menu instead of on the next frame.
            draw(lastFrame)
        }
    }

    /// Key of the state last reported by `logPictureModeIfNeeded`, so a redraw
    /// every frame does not spam the log, only an actual change in mode or
    /// geometry does.
    private var lastLoggedPictureState: String?

    private func draw(_ frame: LibretroFrame) {
        let hadLastFrame = renderer?.lastFrame != nil
        switch pictureMode {
        case .classic: drawClassic(frame)
        case .sharp: drawSharp(frame)
        }
        // After the switch above, `metalLayer.drawableSize` is whatever this
        // mode just set it to, so the log reports the size actually in effect.
        logPictureModeIfNeeded(frame: frame, hadLastFrame: hadLastFrame)
    }

    /// Logs the one line #419 asks for: what the current picture mode
    /// resolves to, once per distinct mode/geometry rather than per frame.
    /// Covers both the start (first frame) and a live switch from the pause
    /// menu (the mode in the key changes, so the next draw, whether a fresh
    /// frame or `pictureMode`'s immediate redraw of `lastFrame` above, logs).
    private func logPictureModeIfNeeded(frame: LibretroFrame, hadLastFrame: Bool) {
        let source = CGSize(width: frame.width, height: frame.height)
        let scale = traitCollection.displayScale
        let key = """
            \(pictureMode.rawValue)|\(Int(source.width))x\(Int(source.height))|\
            \(Int(bounds.width))x\(Int(bounds.height))|\(scale)
            """
        guard key != lastLoggedPictureState else { return }
        lastLoggedPictureState = key

        let aspect = displayAspectRatio ?? source.width / source.height
        let target = LibretroSharpScaling.targetSize(bounds: bounds.size, scale: scale, aspectRatio: aspect, source: source)
        let factor = LibretroSharpScaling.prescale(source: Int(source.height), target: Int(target.height))

        Self.log.info("""
            picture mode \(self.pictureMode.rawValue, privacy: .public) core \(self.coreIdentifier, privacy: .public) \
            source \(Int(source.width))x\(Int(source.height)) \
            bounds \(Int(self.bounds.width))x\(Int(self.bounds.height))pt scale \(Double(scale)) \
            drawable \(Int(self.metalLayer.drawableSize.width))x\(Int(self.metalLayer.drawableSize.height)) \
            factor \(factor)x hadLastFrame \(hadLastFrame, privacy: .public) redrew true
            """)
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
