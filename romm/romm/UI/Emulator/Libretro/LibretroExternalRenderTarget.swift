import UIKit

/// Sends libretro's picture to an external display.
///
/// The phone draws with Metal, the TV gets a `CGImage` of the same frame, built
/// only while this target renders.
@MainActor
final class LibretroExternalRenderTarget: PExternalRenderTarget {

    private weak var videoView: LibretroVideoView?

    init(videoView: LibretroVideoView) {
        self.videoView = videoView
    }

    func startRendering(into surface: PExternalDisplaySurface) {
        videoView?.mirrorLayer = surface.videoLayer
    }

    func stopRendering() {
        videoView?.mirrorLayer = nil
    }

    /// The mirror assignment in `LibretroVideoView.libretroDidProduceFrame` is the seam.
    var reportsFrameRate: Bool { true }
}
