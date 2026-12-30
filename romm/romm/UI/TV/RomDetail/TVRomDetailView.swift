//
//  TVRomDetailView.swift
//  romm-tv
//
//  Hero and tabs for one ROM, over a blurred full-screen backdrop of the
//  cover itself.
//

import SwiftUI

struct TVRomDetailView: View {
    @State private var viewModel: TVRomDetailViewModel
    @FocusState private var isPlayFocused: Bool
    @FocusState private var isMoreFocused: Bool
    @State private var showDeleteConfirmation = false
    @State private var isSummaryExpanded = false

    private let dependencies: TVDependencies

    init(viewModel: TVRomDetailViewModel, dependencies: TVDependencies) {
        _viewModel = State(wrappedValue: viewModel)
        self.dependencies = dependencies
    }

    var body: some View {
        ZStack {
            backdrop

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: RommSpacing.sectionSpacing) {
                    TVRomDetailHeroView(
                        viewModel: viewModel,
                        isPlayFocused: $isPlayFocused,
                        isMoreFocused: $isMoreFocused,
                        showDeleteConfirmation: $showDeleteConfirmation
                    )
                    TVRomDetailTabsView(viewModel: viewModel, isSummaryExpanded: $isSummaryExpanded)
                }
                .padding(.horizontal, RommSpacing.screenMarginHorizontal)
                .padding(.vertical, RommSpacing.screenMarginVertical)
            }
            .scrollClipDisabled()
        }
        .task { await viewModel.load() }
        .task { await viewModel.loadStreamingOffer() }
        .task(id: viewModel.selectedRom.id) { await viewModel.loadGameData() }
        .task { await viewModel.collectionMembership.load() }
        // The Download button that held focus is gone once the download ends.
        // Switching to a downloaded variant leaves focus on the version menu.
        .onChange(of: PlayTarget(romId: viewModel.selectedRom.id, canPlay: viewModel.canPlay)) { old, new in
            if new.canPlay, old.romId == new.romId { isPlayFocused = true }
        }
        // Back only pops this screen while something on it holds focus, so
        // put it back on Play rather than trusting the cover to restore it.
        .fullScreenCover(item: $viewModel.activePlayback, onDismiss: {
            isPlayFocused = true
            TVPlayerFocusLog.logFocusAfterDismiss(from: "detail")
        }) { playback in
            TVLibretroPlayerView(
                playback: playback,
                getLastSyncUseCase: viewModel.getLastSyncUseCase,
                onQuit: { viewModel.endPlayback() }
            )
        }
        .fullScreenCover(item: $viewModel.activeStream, onDismiss: {
            // Back to where it was started, Play may be a download label by now.
            if viewModel.streamPlacement == .moreMenu { isMoreFocused = true } else { isPlayFocused = true }
            TVPlayerFocusLog.logFocusAfterDismiss(from: "stream")
        }) { game in
            dependencies.makeStreamView(game: game, onQuit: { viewModel.activeStream = nil })
        }
        .fullScreenCover(item: $viewModel.activeManual) { manual in
            TVManualReaderView(model: manual, onClose: { viewModel.activeManual = nil })
        }
        .redownloadOverlay(
            isPresented: viewModel.isRedownloading || viewModel.redownloadFailureMessage != nil,
            romName: viewModel.selectedTitle,
            status: viewModel.redownloadStatus,
            failureMessage: viewModel.redownloadFailureMessage,
            onCancel: { viewModel.cancelRedownload() },
            onDismissFailure: { viewModel.dismissRedownloadFailure() }
        )
        .confirmationDialog(
            "Delete \(viewModel.selectedTitle) from this Apple TV?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) { viewModel.deleteFromThisAppleTV() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private struct PlayTarget: Equatable {
        let romId: Int
        let canPlay: Bool
    }

    private var backdrop: some View {
        TVCoverImage(url: viewModel.rom.detailCoverURL.flatMap(URL.init))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .blur(radius: 50)
            .overlay(RommColors.background.opacity(0.75))
            .ignoresSafeArea()
    }
}
