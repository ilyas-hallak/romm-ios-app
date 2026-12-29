//
//  TVManualReaderView.swift
//  romm-tv
//
//  A game's manual, one page at a time. The remote drives it directly, a pad
//  too outside the player. Inside the player the pause menu forwards the
//  pad's commands to the model.
//

import SwiftUI

struct TVManualReaderView: View {
    let model: TVManualReaderModel
    let onClose: () -> Void

    @Environment(\.displayScale) private var displayScale
    @FocusState private var isFocused: Bool
    @State private var showsControls = true

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black
                content(viewport: geometry.size)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .overlay(alignment: .bottomTrailing) { controls }
            .contentShape(Rectangle())
            .focusable()
            .focused($isFocused)
            .onMoveCommand { model.handle(EmulatorMenuCommand($0)) }
            .onTapGesture { model.handle(.confirm) }
            .onExitCommand(perform: onClose)
            .task { await model.load(viewport: geometry.size, displayScale: displayScale) }
        }
        .ignoresSafeArea()
        .onAppear { isFocused = true }
        .onDisappear { model.close() }
        .task(id: ControlsTrigger(page: model.pageIndex, isZoomed: model.isZoomed, phase: model.phase)) {
            showsControls = true
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            showsControls = false
        }
    }

    private struct ControlsTrigger: Equatable {
        let page: Int
        let isZoomed: Bool
        let phase: TVManualReaderModel.Phase
    }

    @ViewBuilder
    private func content(viewport: CGSize) -> some View {
        switch model.phase {
        case .loading(let progress):
            VStack(spacing: RommSpacing.contentSpacing) {
                ProgressView()
                Text(progress.map { "Loading manual, \(Int(($0 * 100).rounded()))%" } ?? "Loading manual…")
                    .font(RommTypography.body)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        case .failed(let message):
            VStack(spacing: RommSpacing.contentSpacing) {
                Image(systemName: "book.closed")
                    .font(.system(size: 60))
                    .foregroundStyle(.secondary)
                Text("Can't Open Manual")
                    .font(RommTypography.heading)
                Text(message)
                    .font(RommTypography.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 1000)
            }
        case .reading:
            if let page = model.page {
                pageImage(page, viewport: viewport)
            } else {
                ProgressView()
            }
        }
    }

    private func pageImage(_ page: ManualPageImage, viewport: CGSize) -> some View {
        let layout = ManualPageLayout(pageSize: page.layout.pageSize, viewport: viewport, isZoomed: model.isZoomed)
        let size = layout.displaySize
        return Image(uiImage: page.image)
            .resizable()
            .interpolation(.high)
            .frame(width: size.width, height: size.height)
            .offset(
                x: layout.maximumOffset.x / 2 - model.offset.x,
                y: layout.maximumOffset.y / 2 - model.offset.y
            )
            .frame(width: viewport.width, height: viewport.height)
            .clipped()
            .animation(.easeOut(duration: 0.2), value: model.offset)
            .id(model.pageIndex)
            .accessibilityLabel("Page \(model.pageIndex + 1) of \(model.pageCount)")
    }

    @ViewBuilder
    private var controls: some View {
        if model.phase == .reading {
            VStack(alignment: .trailing, spacing: RommSpacing.tightSpacing) {
                Text("\(model.pageIndex + 1) of \(model.pageCount)")
                    .font(RommTypography.body.weight(.semibold))
                    .monospacedDigit()
                Label("Turn pages", systemImage: "arrow.left.arrow.right")
                    .font(RommTypography.caption)
                Label(model.isZoomed ? "Whole page" : "Zoom", systemImage: "button.horizontal.top.press")
                    .font(RommTypography.caption)
            }
            .foregroundStyle(.white)
            .padding(.vertical, RommSpacing.rowSpacing)
            .padding(.horizontal, RommSpacing.contentSpacing)
            .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: RommRadii.field))
            .padding(.horizontal, RommSpacing.screenMarginHorizontal)
            .padding(.vertical, RommSpacing.screenMarginVertical)
            .opacity(showsControls ? 1 : 0)
            .animation(.easeOut(duration: 0.3), value: showsControls)
        }
    }
}

private extension EmulatorMenuCommand {
    init(_ direction: MoveCommandDirection) {
        switch direction {
        case .left: self = .left
        case .right: self = .right
        case .up: self = .up
        case .down: self = .down
        @unknown default: self = .right
        }
    }
}
