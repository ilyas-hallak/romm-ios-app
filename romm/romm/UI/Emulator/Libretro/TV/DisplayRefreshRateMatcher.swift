import Foundation

/// A display that can be asked to retime itself to match playing content, the
/// shape of `AVDisplayManager` reduced to what the policy below needs. Kept
/// free of `AVKit`/`CoreMedia` types so `DisplayRefreshRateMatcher` is
/// testable on every platform; `SystemDisplayCriteriaMatcher` below is the
/// real, tvOS-only implementation.
@MainActor
protocol PDisplayCriteriaMatching: AnyObject {
    /// Whether the user has "Match Content -> Match Frame Rate" switched on
    /// in Settings -> Video and Audio. The display only actually retimes
    /// when this is true; a request with it off is silently ignored.
    var isDisplayCriteriaMatchingEnabled: Bool { get }

    /// The refresh rate currently requested, or `nil` to leave the display at
    /// whatever rate it already runs.
    var requestedRefreshRate: Double? { get set }
}

/// Matches the TV's display refresh rate to the running libretro core's frame
/// rate, so a PAL game at 50 Hz (or an NTSC one at 59.94) doesn't judder on a
/// flat 60 Hz panel.
///
/// Once the display actually retimes, `DisplayLinkDriver` needs no change of
/// its own: its ticks already follow the panel's real refresh rate, so a
/// 50 Hz panel lands back on one `retro_run` per tick through the existing
/// accumulator in `LibretroFrontend.stepEmulation`.
@MainActor
final class DisplayRefreshRateMatcher {
    private let matcher: PDisplayCriteriaMatching
    private let hintPreference: PPALFrameRateHintPreference
    private var lastRequestedFPS: Double?

    /// How far from 60 Hz a rate has to be before the hint is worth showing.
    /// The display is asked to match the exact rate regardless (NTSC's 59.94
    /// and 60.1 included), a gap this small just isn't worth nagging about.
    private static let hintRateTolerance = 1.0

    init(matcher: PDisplayCriteriaMatching, hintPreference: PPALFrameRateHintPreference) {
        self.matcher = matcher
        self.hintPreference = hintPreference
    }

    /// Called once the core reports its rate after loading, and again
    /// whenever it retimes mid-game (Flycast recomputes PAL/NTSC from the SPG
    /// registers on a video mode change).
    func coreFPSChanged(to fps: Double) {
        guard fps.isFinite, fps > 0 else { return }
        matcher.requestedRefreshRate = fps
        lastRequestedFPS = fps
        Logger.performance.info(String(
            format: "display: requesting %.4f Hz, matching %@",
            fps, matcher.isDisplayCriteriaMatchingEnabled ? "enabled" : "disabled"
        ))
    }

    /// Hands the display back to the system's own rate for good, once the
    /// game is gone (quit, error).
    func reset() {
        guard lastRequestedFPS != nil else { return }
        lastRequestedFPS = nil
        matcher.requestedRefreshRate = nil
        Logger.performance.info("display: reset to the system default rate")
    }

    /// Hands the display back to the system's own rate without forgetting
    /// what was requested, for a trip to the background: the game is still
    /// running, it just shouldn't hold a display mode behind another app.
    func suspend() {
        guard lastRequestedFPS != nil else { return }
        matcher.requestedRefreshRate = nil
    }

    /// Re-applies the suspended rate on returning to the foreground.
    func resumeIfNeeded() {
        guard let fps = lastRequestedFPS else { return }
        matcher.requestedRefreshRate = fps
    }

    /// Whether the one-time hint to enable Match Frame Rate is worth showing
    /// right now: a rate clearly off 60 Hz was requested, the system setting
    /// is off, and the user has not dismissed the hint before.
    var shouldShowHint: Bool {
        guard let fps = lastRequestedFPS else { return false }
        return abs(fps - 60) > Self.hintRateTolerance
            && !matcher.isDisplayCriteriaMatchingEnabled
            && !hintPreference.hasDismissedHint
    }

    func dismissHint() {
        hintPreference.hasDismissedHint = true
    }
}

#if os(tvOS)
import AVKit
import CoreMedia
import UIKit

/// Forwards to the key window's `AVDisplayManager`. Looked up fresh on every
/// access rather than cached: the window scene can be rebuilt behind the
/// session's back, and vending it again is cheap.
final class SystemDisplayCriteriaMatcher: PDisplayCriteriaMatching {
    private var displayManager: AVDisplayManager? {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first?.avDisplayManager
    }

    /// `AVDisplayCriteria` doesn't expose the rate back for reading, so the
    /// last value handed in is kept here instead.
    private var lastRequestedRate: Double?

    var isDisplayCriteriaMatchingEnabled: Bool {
        displayManager?.isDisplayCriteriaMatchingEnabled ?? false
    }

    var requestedRefreshRate: Double? {
        get { lastRequestedRate }
        set {
            lastRequestedRate = newValue
            guard let newValue else {
                displayManager?.preferredDisplayCriteria = nil
                return
            }
            displayManager?.preferredDisplayCriteria = Self.makeCriteria(refreshRate: newValue)
        }
    }

    /// Builds a minimal SDR (BT.709) format description purely to carry the
    /// refresh rate: the libretro video pipeline never produces HDR, and the
    /// codec type and pixel dimensions don't affect which display mode gets
    /// picked, only the refresh rate and colour tags do.
    private static func makeCriteria(refreshRate: Double) -> AVDisplayCriteria? {
        let extensions: [CFString: Any] = [
            kCMFormatDescriptionExtension_ColorPrimaries: kCVImageBufferColorPrimaries_ITU_R_709_2 as String,
            kCMFormatDescriptionExtension_TransferFunction: kCVImageBufferTransferFunction_ITU_R_709_2 as String,
            kCMFormatDescriptionExtension_YCbCrMatrix: kCVImageBufferYCbCrMatrix_ITU_R_709_2 as String
        ]
        var description: CMVideoFormatDescription?
        let status = CMVideoFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            codecType: kCMVideoCodecType_H264,
            width: 640,
            height: 480,
            extensions: extensions as CFDictionary,
            formatDescriptionOut: &description
        )
        guard status == noErr, let description else { return nil }
        return AVDisplayCriteria(refreshRate: Float(refreshRate), formatDescription: description)
    }
}
#endif
