import Foundation
import Testing
import UIKit
@testable import romm

@MainActor
struct TVManualReaderModelTests {
    private let screen = CGSize(width: 1920, height: 1080)
    private let repository = FakeManualFileRepository()

    private func makeModel(pages: Int? = 3, pageSize: CGSize = CGSize(width: 600, height: 800)) async -> TVManualReaderModel {
        let model = TVManualReaderModel(
            romId: 7, title: "Game", repository: repository,
            makeRenderer: { _ in FakeRenderer(pages: pages, pageSize: pageSize) }
        )
        await model.load(viewport: screen, displayScale: 1)
        await waitUntil { model.page != nil || model.phase != .reading }
        return model
    }

    @Test func turnsPagesAndStopsAtBothEnds() async {
        let model = await makeModel()

        model.handle(.left)
        #expect(model.pageIndex == 0)
        model.handle(.right)
        model.handle(.right)
        model.handle(.right)
        #expect(model.pageIndex == 2)
    }

    @Test func upAndDownDoNothingOnAWholePage() async {
        let model = await makeModel()
        model.handle(.down)
        #expect(model.pageIndex == 0)
        #expect(model.offset == .zero)
    }

    @Test func aZoomedPageScrollsDownBeforeItTurns() async {
        let model = await makeModel()
        model.handle(.confirm)
        #expect(model.isZoomed)

        // 2160 points tall on a 1080 screen, half a screen per press.
        model.handle(.down)
        model.handle(.down)
        #expect(model.pageIndex == 0)
        #expect(model.offset.y == 1080)

        model.handle(.down)
        #expect(model.pageIndex == 1)
        #expect(model.offset == .zero)

        await waitUntil { model.page != nil }
        model.handle(.up)
        #expect(model.pageIndex == 0)
        #expect(model.offset.y == 1080)
    }

    @Test func aZoomedDoublePageMovesSidewaysBeforeItTurns() async {
        let model = await makeModel(pageSize: CGSize(width: 1600, height: 1000))
        model.handle(.confirm)

        model.handle(.right)
        #expect(model.pageIndex == 0)
        #expect(model.offset.x > 0)

        for _ in 0..<5 where model.pageIndex == 0 { model.handle(.right) }
        #expect(model.pageIndex == 1)
    }

    @Test func opensAgainOnTheLastPage() async {
        let first = await makeModel()
        first.handle(.right)

        let second = await makeModel()
        #expect(second.pageIndex == 1)
    }

    @Test func aFileThatIsNoPDFShowsAMessageAndIsNotKept() async {
        let model = await makeModel(pages: nil)
        guard case .failed = model.phase else {
            Issue.record("Expected a failure, got \(model.phase)")
            return
        }
        #expect(repository.discardedRomIds == [7])
    }

    @Test func aFailedDownloadShowsItsMessage() async {
        repository.result = .failure(ManualFileError.notAvailable)
        let model = await makeModel()
        #expect(model.phase == .failed(message: ManualFileError.notAvailable.localizedDescription))
    }

    private func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(2)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}

struct ManualPageLayoutTests {
    private let screen = CGSize(width: 1920, height: 1080)

    @Test(arguments: [
        CGSize(width: 600, height: 800), CGSize(width: 1600, height: 1000), CGSize(width: 500, height: 500),
        CGSize(width: 3000, height: 400),
    ])
    func aWholePageFitsTheScreen(page: CGSize) {
        let layout = ManualPageLayout(pageSize: page, viewport: screen, isZoomed: false)
        #expect(layout.displaySize.width <= screen.width + 0.01)
        #expect(layout.displaySize.height <= screen.height + 0.01)
        #expect(layout.maximumOffset.x < 0.01 && layout.maximumOffset.y < 0.01)
    }

    @Test func aZoomedSinglePageNeverGetsWiderThanTheScreen() {
        let layout = ManualPageLayout(pageSize: CGSize(width: 500, height: 500), viewport: screen, isZoomed: true)
        #expect(abs(layout.displaySize.width - 1920) < 0.01)
        #expect(layout.maximumOffset.x < 0.01)
    }

    @Test func limitsTheBitmapOfAZoomedPage() {
        let layout = ManualPageLayout(pageSize: CGSize(width: 1600, height: 1000), viewport: screen, isZoomed: true)
        let scale = layout.pixelScale(displayScale: 2)
        #expect(layout.displaySize.width * layout.displaySize.height * scale * scale <= 16_000_001)
    }
}

struct ManualPageRendererTests {
    @Test func drawsAPageUprightAndInTheRightColours() async throws {
        let url = try makePDF()
        defer { try? FileManager.default.removeItem(at: url) }
        let renderer = ManualPageRenderer(fileURL: url)

        #expect(await renderer.pageCount() == 2)
        let page = try #require(await renderer.render(
            page: 1, viewport: CGSize(width: 400, height: 200), isZoomed: false, displayScale: 1
        ))
        #expect(page.layout.displaySize == CGSize(width: 100, height: 200))
        // The top half of the page is red, the bottom half stays white.
        #expect(colour(of: page.image, x: 50, y: 50) == [255, 0, 0])
        #expect(colour(of: page.image, x: 50, y: 150) == [255, 255, 255])
    }

    @Test func rejectsAFileThatIsNoPDF() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
        try Data("<html></html>".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(await ManualPageRenderer(fileURL: url).pageCount() == nil)
    }

    private func makePDF() throws -> URL {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 600)
        let data = UIGraphicsPDFRenderer(bounds: bounds).pdfData { context in
            context.beginPage()
            context.beginPage()
            UIColor(red: 1, green: 0, blue: 0, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 300))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
        try data.write(to: url)
        return url
    }

    private func colour(of image: UIImage, x: Int, y: Int) -> [UInt8] {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        guard let context, let cgImage = image.cgImage else { return [] }
        context.draw(cgImage, in: CGRect(x: -x, y: y - cgImage.height + 1, width: cgImage.width, height: cgImage.height))
        return Array(pixel.prefix(3))
    }
}

private struct FakeRenderer: PManualPageRendering {
    let pages: Int?
    let pageSize: CGSize

    func pageCount() async -> Int? { pages }

    func render(page: Int, viewport: CGSize, isZoomed: Bool, displayScale: CGFloat) async -> ManualPageImage? {
        ManualPageImage(
            image: UIImage(),
            layout: ManualPageLayout(pageSize: pageSize, viewport: viewport, isZoomed: isZoomed)
        )
    }
}
