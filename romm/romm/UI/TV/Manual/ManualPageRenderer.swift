//
//  ManualPageRenderer.swift
//  romm
//
//  Draws single pages of a PDF into images. tvOS has no PDFKit.
//

import UIKit

struct ManualPageImage {
    let image: UIImage
    let layout: ManualPageLayout
}

protocol PManualPageRendering: Sendable {
    /// `nil` when the file is no PDF that can be shown.
    func pageCount() async -> Int?
    func render(page: Int, viewport: CGSize, isZoomed: Bool, displayScale: CGFloat) async -> ManualPageImage?
}

/// An actor, so only one page is drawn at a time.
actor ManualPageRenderer: PManualPageRendering {
    private let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    func pageCount() -> Int? {
        guard let count = openDocument()?.numberOfPages, count > 0 else { return nil }
        return count
    }

    func render(page: Int, viewport: CGSize, isZoomed: Bool, displayScale: CGFloat) -> ManualPageImage? {
        guard !Task.isCancelled else { return nil }
        return autoreleasepool {
            guard let document = openDocument(), let page = document.page(at: page + 1) else { return nil }
            let box = page.getBoxRect(.cropBox)
            let isSideways = page.rotationAngle % 180 != 0
            let size = isSideways ? CGSize(width: box.height, height: box.width) : box.size
            let layout = ManualPageLayout(pageSize: size, viewport: viewport, isZoomed: isZoomed)
            guard layout.displaySize.width >= 1, layout.displaySize.height >= 1 else { return nil }

            let format = UIGraphicsImageRendererFormat()
            format.scale = layout.pixelScale(displayScale: displayScale)
            format.opaque = true
            format.preferredRange = .standard
            let image = UIGraphicsImageRenderer(size: layout.displaySize, format: format).image { renderer in
                let context = renderer.cgContext
                context.setFillColor(UIColor.white.cgColor)
                context.fill(CGRect(origin: .zero, size: layout.displaySize))
                // PDF pages have their origin at the bottom left.
                context.translateBy(x: 0, y: layout.displaySize.height)
                context.scaleBy(x: layout.displaySize.width / size.width, y: -layout.displaySize.height / size.height)
                context.concatenate(page.getDrawingTransform(
                    .cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true
                ))
                context.interpolationQuality = .high
                context.drawPDFPage(page)
            }
            return ManualPageImage(image: image, layout: layout)
        }
    }

    /// Opened again for every page: the document keeps what it decoded, which
    /// adds up quickly in a scanned manual.
    private func openDocument() -> CGPDFDocument? {
        guard let document = CGPDFDocument(fileURL as CFURL) else { return nil }
        if document.isEncrypted, !document.isUnlocked, !document.unlockWithPassword("") { return nil }
        return document
    }
}
