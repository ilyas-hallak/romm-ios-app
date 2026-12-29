//
//  TVManualReaderModel.swift
//  romm
//
//  Loads a game's manual and turns the remote's and the pad's directions
//  into page turns, or into movement on a zoomed page.
//

import Foundation
import Observation

@Observable
@MainActor
final class TVManualReaderModel: Identifiable {
    enum Phase: Equatable {
        case loading(progress: Double?)
        case reading
        case failed(message: String)
    }

    private(set) var phase: Phase = .loading(progress: nil)
    private(set) var pageIndex = 0
    private(set) var pageCount = 0
    private(set) var isZoomed = false
    private(set) var offset = CGPoint.zero
    /// The page on screen, `nil` until it is drawn.
    private(set) var page: ManualPageImage?

    let title: String
    private let romId: Int
    private let repository: PManualFileRepository
    private let makeRenderer: (URL) -> PManualPageRendering

    private var renderer: PManualPageRendering?
    private var viewport = CGSize.zero
    private var displayScale: CGFloat = 1
    /// The current page and its neighbours, not zoomed.
    @ObservationIgnored private var fittedPages: [Int: ManualPageImage] = [:]
    @ObservationIgnored private var renderTask: Task<Void, Never>?

    /// How much of the screen one press moves a zoomed page.
    private static let panFraction: CGFloat = 0.5

    init(
        romId: Int,
        title: String,
        repository: PManualFileRepository,
        makeRenderer: @escaping (URL) -> PManualPageRendering = { ManualPageRenderer(fileURL: $0) }
    ) {
        self.romId = romId
        self.title = title
        self.repository = repository
        self.makeRenderer = makeRenderer
    }

    func load(viewport: CGSize, displayScale: CGFloat) async {
        self.viewport = viewport
        self.displayScale = displayScale
        guard renderer == nil else { return }
        phase = .loading(progress: nil)
        do {
            let file = try await repository.manualFile(romId: romId) { [weak self] progress in
                guard let self, case .loading = self.phase else { return }
                self.phase = .loading(progress: progress)
            }
            let renderer = makeRenderer(file)
            guard let pageCount = await renderer.pageCount() else {
                repository.discardManual(romId: romId)
                phase = .failed(message: String(localized: "This manual can't be opened. The file on your server may be damaged."))
                return
            }
            guard !Task.isCancelled else { return }
            self.renderer = renderer
            self.pageCount = pageCount
            phase = .reading
            show(page: min(repository.lastReadPage(romId: romId), pageCount - 1))
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(message: error.localizedDescription)
        }
    }

    func close() {
        renderTask?.cancel()
        fittedPages = [:]
    }

    func handle(_ command: EmulatorMenuCommand) {
        guard phase == .reading else { return }
        switch command {
        case .right: if !pan(x: 1, y: 0) { turnPage(by: 1) }
        case .left: if !pan(x: -1, y: 0) { turnPage(by: -1) }
        case .down where isZoomed: if !pan(x: 0, y: 1) { turnPage(by: 1) }
        case .up where isZoomed: if !pan(x: 0, y: -1) { turnPage(by: -1, startingAtBottom: true) }
        case .confirm: toggleZoom()
        case .up, .down, .back: break
        }
    }

    private func toggleZoom() {
        isZoomed.toggle()
        offset = .zero
        show(page: pageIndex)
    }

    private func turnPage(by delta: Int, startingAtBottom: Bool = false) {
        let target = pageIndex + delta
        guard (0..<pageCount).contains(target) else { return }
        offset = CGPoint(x: 0, y: startingAtBottom ? maximumOffset.y : 0)
        show(page: target)
    }

    /// - Returns: Whether there was anything left to move to.
    private func pan(x: CGFloat, y: CGFloat) -> Bool {
        let moved = clamped(CGPoint(
            x: offset.x + x * viewport.width * Self.panFraction,
            y: offset.y + y * viewport.height * Self.panFraction
        ))
        guard moved != offset else { return false }
        offset = moved
        return true
    }

    private var maximumOffset: CGPoint {
        guard isZoomed, let layout = page?.layout else { return .zero }
        return ManualPageLayout(pageSize: layout.pageSize, viewport: viewport, isZoomed: true).maximumOffset
    }

    private func clamped(_ point: CGPoint) -> CGPoint {
        CGPoint(x: min(max(point.x, 0), maximumOffset.x), y: min(max(point.y, 0), maximumOffset.y))
    }

    private func show(page index: Int) {
        pageIndex = index
        repository.setLastReadPage(index, romId: romId)
        page = fittedPages[index]
        fittedPages = fittedPages.filter { abs($0.key - index) <= 1 }
        renderTask?.cancel()
        renderTask = Task { [weak self] in await self?.render(page: index) }
    }

    private func render(page index: Int) async {
        guard let fitted = await fittedPage(index) else { return }
        // Stands in for the zoomed page until that is drawn.
        page = fitted
        offset = clamped(offset)
        if isZoomed, let zoomed = await draw(page: index, isZoomed: true) {
            page = zoomed
        }
        for neighbour in [index + 1, index - 1] where (0..<pageCount).contains(neighbour) {
            _ = await fittedPage(neighbour)
        }
    }

    private func fittedPage(_ index: Int) async -> ManualPageImage? {
        if let cached = fittedPages[index] { return cached }
        guard let drawn = await draw(page: index, isZoomed: false) else { return nil }
        fittedPages[index] = drawn
        return drawn
    }

    private func draw(page index: Int, isZoomed: Bool) async -> ManualPageImage? {
        guard let renderer, !Task.isCancelled else { return nil }
        let drawn = await renderer.render(page: index, viewport: viewport, isZoomed: isZoomed, displayScale: displayScale)
        return Task.isCancelled ? nil : drawn
    }
}
