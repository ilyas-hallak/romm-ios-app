import CoreGraphics
import Testing
@testable import romm

@MainActor
struct LibretroDisplayAspectTests {
    private func isClose(_ value: CGFloat?, to expected: CGFloat) -> Bool {
        guard let value else { return false }
        return abs(value - expected) < 0.0001
    }

    private func geometry(base: (UInt32, UInt32), aspect: Float) -> LibretroABI.GameGeometry {
        .init(base_width: base.0, base_height: base.1, max_width: base.0, max_height: base.1, aspect_ratio: aspect)
    }

    /// PC Engine renders 256x232 but means 4:3.
    @Test func theCoresReportedAspectWins() {
        let ratio = LibretroDisplayAspect.ratio(geometry: geometry(base: (256, 232), aspect: 4.0 / 3.0), frameWidth: 256, frameHeight: 232)
        #expect(isClose(ratio, to: 4.0 / 3.0))
    }

    @Test func zeroAspectFallsBackToTheBaseSize() {
        let ratio = LibretroDisplayAspect.ratio(geometry: geometry(base: (160, 144), aspect: 0), frameWidth: 320, frameHeight: 144)
        #expect(isClose(ratio, to: 160.0 / 144.0))
    }

    @Test func withoutGeometryTheFrameSizeIsUsed() {
        let ratio = LibretroDisplayAspect.ratio(geometry: geometry(base: (0, 0), aspect: -1), frameWidth: 240, frameHeight: 160)
        #expect(isClose(ratio, to: 1.5))
    }

    @Test func nothingKnownIsNil() {
        #expect(LibretroDisplayAspect.ratio(geometry: geometry(base: (0, 0), aspect: .nan), frameWidth: 0, frameHeight: 0) == nil)
    }

    @Test func thePlayStationPreferenceStillApplies() {
        let ratio = LibretroDisplayAspect.displayRatio(core: .pcsxRearmed, preference: .sixteenNine, coreRatio: 4.0 / 3.0)
        #expect(isClose(ratio, to: 16.0 / 9.0))
    }

    @Test func fullWidthLeavesPlayStationToTheCore() {
        let ratio = LibretroDisplayAspect.displayRatio(core: .pcsxRearmed, preference: .fill, coreRatio: 4.0 / 3.0)
        #expect(isClose(ratio, to: 4.0 / 3.0))
    }

    /// The preference is stored for PlayStation, a Game Gear game must not
    /// be pulled to its default 4:3.
    @Test func otherCoresIgnoreThePlayStationPreference() {
        let ratio = LibretroDisplayAspect.displayRatio(core: .genesisPlusGX, preference: .fourThree, coreRatio: 10.0 / 9.0)
        #expect(isClose(ratio, to: 10.0 / 9.0))
    }

    @Test func theVideoViewStretchesOnceItKnowsTheShape() {
        let view = LibretroVideoView(frame: .zero)
        var changes = 0
        view.onDisplayAspectRatioChange = { changes += 1 }

        view.libretroDidChangeDisplayAspectRatio(4.0 / 3.0)

        #expect(isClose(view.displayAspectRatio, to: 4.0 / 3.0))
        #expect(view.layer.contentsGravity == .resize)
        #expect(changes == 1)
    }
}
