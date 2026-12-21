import Testing
import UIKit
import CoreGraphics
@testable import romm

/// `LibretroVideoView.pictureMode`'s live switch: it has to redraw at once
/// from the last frame, and `drawClassic` has to undo whatever drawable size
/// `drawSharp` left behind rather than inheriting it. See #419.
@MainActor
struct LibretroVideoViewPictureModeTests {

    private let snes = CGSize(width: 256, height: 224)

    /// Never freed on purpose: `CGDataProvider`/the Metal buffer copy keep the
    /// pointer without copying, and the frame outlives this call.
    private func makeFrame() -> UnsafeMutableRawPointer {
        let byteCount = Int(snes.width) * Int(snes.height) * 2
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: byteCount, alignment: 2)
        buffer.initializeMemory(as: UInt8.self, repeating: 0xFF, count: byteCount)
        return buffer
    }

    private func sendFrame(to view: LibretroVideoView) {
        view.libretroDidProduceFrame(
            data: UnsafeRawPointer(makeFrame()), width: UInt32(snes.width), height: UInt32(snes.height),
            pitch: Int(snes.width) * 2, pixelFormat: .rgb565
        )
    }

    /// A wide window so sharp's target size differs from the native frame
    /// regardless of the host's own screen scale.
    private func makeView() -> (view: LibretroVideoView, metalLayer: CAMetalLayer) {
        let view = LibretroVideoView(frame: CGRect(x: 0, y: 0, width: 1920, height: 1080))
        let window = UIWindow(frame: view.frame)
        window.addSubview(view)
        return (view, view.layer as! CAMetalLayer)
    }

    /// Switching back must not leave the sharp-sized drawable behind: classic
    /// always draws at the frame's own size.
    @Test func switchingBackToClassicRestoresTheNativeDrawableSize() {
        let (view, metalLayer) = makeView()
        sendFrame(to: view)
        view.pictureMode = .sharp
        #expect(metalLayer.drawableSize != snes)
        view.pictureMode = .classic
        #expect(metalLayer.drawableSize == snes)
    }

    /// The switch redraws at once from the last frame; nothing here waits for
    /// the core to produce a new one, which is what makes it visible behind
    /// the pause menu while the game is paused.
    @Test func liveSwitchRedrawsFromTheLastFrameWithoutANewFrame() {
        let (view, metalLayer) = makeView()
        sendFrame(to: view)
        #expect(metalLayer.drawableSize == snes)
        view.pictureMode = .sharp
        #expect(metalLayer.drawableSize != snes)
    }

    /// `didSet`'s guard is keyed off the old value, so reassigning the mode
    /// already in effect must not touch the drawable.
    @Test func reassigningTheSameModeIsANoOp() {
        let (view, metalLayer) = makeView()
        sendFrame(to: view)
        view.pictureMode = .classic
        #expect(metalLayer.drawableSize == snes)
    }
}
