//
//  ManualPageLayout.swift
//  romm
//
//  How large a manual page is shown, and how far it can be moved while it is
//  larger than the screen.
//

import CoreGraphics

struct ManualPageLayout: Equatable {
    let pageSize: CGSize
    let viewport: CGSize
    let isZoomed: Bool

    /// 64 MB as a bitmap. A scanned double page at full 4K density would take
    /// several times that, on top of a paused game.
    private static let maximumPixelCount: CGFloat = 16_000_000

    var displaySize: CGSize {
        guard pageSize.width > 0, pageSize.height > 0 else { return .zero }
        let fit = min(viewport.width / pageSize.width, viewport.height / pageSize.height)
        return CGSize(width: pageSize.width * fit * zoom(fit: fit), height: pageSize.height * fit * zoom(fit: fit))
    }

    var maximumOffset: CGPoint {
        CGPoint(
            x: max(0, displaySize.width - viewport.width),
            y: max(0, displaySize.height - viewport.height)
        )
    }

    func pixelScale(displayScale: CGFloat) -> CGFloat {
        let pixels = displaySize.width * displaySize.height * displayScale * displayScale
        guard pixels > Self.maximumPixelCount else { return displayScale }
        return displayScale * (Self.maximumPixelCount / pixels).squareRoot()
    }

    private func zoom(fit: CGFloat) -> CGFloat {
        guard isZoomed else { return 1 }
        // A single page keeps its full width on screen, so reading it only
        // takes up and down. A double page has to move sideways as well.
        let isSinglePage = pageSize.width <= pageSize.height * 1.2
        return isSinglePage ? min(2, viewport.width / (pageSize.width * fit)) : 2
    }
}
