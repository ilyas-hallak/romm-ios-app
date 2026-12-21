import CoreGraphics
import Testing
@testable import romm

struct LibretroSharpScalingTests {

    private let snes = CGSize(width: 256, height: 224)

    /// A 1080p TV at scale 2 renders in 4K, the picture fills the height.
    @Test func fitsTheHeightOnAWideScreen() {
        let size = LibretroSharpScaling.targetSize(
            bounds: CGSize(width: 1920, height: 1080), scale: 2, aspectRatio: 4.0 / 3.0, source: snes
        )
        #expect(size == CGSize(width: 2880, height: 2160))
    }

    /// The view already has the picture's shape, so nothing is cut off.
    @Test func coversViewBoundsThatAlreadyHaveTheShape() {
        let size = LibretroSharpScaling.targetSize(
            bounds: CGSize(width: 1440, height: 1080), scale: 1, aspectRatio: 4.0 / 3.0, source: snes
        )
        #expect(size == CGSize(width: 1440, height: 1080))
    }

    @Test func fitsTheWidthOnATallScreen() {
        let size = LibretroSharpScaling.targetSize(
            bounds: CGSize(width: 1000, height: 1000), scale: 1, aspectRatio: 10.0 / 9.0, source: snes
        )
        #expect(size == CGSize(width: 1000, height: 900))
    }

    @Test func fallsBackToTheSourceBeforeLayout() {
        let size = LibretroSharpScaling.targetSize(bounds: .zero, scale: 2, aspectRatio: 4.0 / 3.0, source: snes)
        #expect(size == snes)
    }

    @Test(arguments: [
        (224, 2160, 9),
        (256, 2880, 11),
        (144, 1080, 7),
        (160, 1200, 7),
        (224, 448, 2),
        (224, 200, 1),
        (0, 1080, 1),
    ])
    func prescaleIsTheLargestWholeFactorThatFits(source: Int, target: Int, expected: Int) {
        #expect(LibretroSharpScaling.prescale(source: source, target: target) == expected)
    }
}
