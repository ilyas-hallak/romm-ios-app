//
//  TVRootView.swift
//  romm-tv
//
//  Pairing until a session exists, then the library.
//

import SwiftUI

struct TVRootView: View {
    let dependencies: TVDependencies
    @State private var session: TVSessionStore
    @State private var continuePlaying: TVContinuePlayingController
    @Environment(\.scenePhase) private var scenePhase

    init(dependencies: TVDependencies? = nil) {
        let dependencies = dependencies ?? .shared
        self.dependencies = dependencies
        _session = State(wrappedValue: TVSessionStore(
            setupRepository: dependencies.setupRepository,
            downloadQueueManager: dependencies.downloadQueueManager
        ))
        _continuePlaying = State(wrappedValue: TVContinuePlayingController(
            getContinuePlaying: dependencies.makeGetContinuePlayingUseCase(),
            playbackHandler: dependencies.playbackHandler,
            publisher: TVTopShelfPublisher(),
            gameReadyCoordinator: dependencies.gameReadyCoordinator,
            getLastSyncUseCase: dependencies.getLastSyncUseCase
        ))
    }

    var body: some View {
        Group {
            if session.isPaired {
                TVTabView(dependencies: dependencies, continuePlaying: continuePlaying, onLogOut: logOut)
            } else {
                TVPairingView(viewModel: makePairingViewModel())
            }
        }
        // tvOS is always dark, before and after pairing, regardless of the
        // system appearance.
        .preferredColorScheme(.dark)
        .onOpenURL { url in
            guard session.isPaired, let romId = TopShelfLink.romId(from: url) else { return }
            Task { await continuePlaying.play(romId: romId) }
        }
        // Leaving the app also refreshes, so a game started from Downloads or
        // a detail screen reaches the Top Shelf before it is shown.
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase != .inactive, session.isPaired { continuePlaying.reload() }
        }
        .fullScreenCover(item: $continuePlaying.activePlayback, onDismiss: {
            TVPlayerFocusLog.logFocusAfterDismiss(from: "home")
        }) { playback in
            TVLibretroPlayerView(
                romFileURL: playback.romFileURL,
                romId: playback.romId,
                romName: playback.romName,
                romCoverURL: playback.romCoverURL,
                core: playback.core,
                resumeSlot: playback.resumeSlot,
                cloudSync: playback.cloudSync,
                getLastSyncUseCase: continuePlaying.getLastSyncUseCase,
                sharesStatesWithIPhone: playback.sharesStatesWithIPhone,
                controllerProfilePreference: playback.controllerProfilePreference,
                ps1ResolutionPreference: playback.ps1ResolutionPreference,
                picturePreference: playback.picturePreference,
                rewindPreference: playback.rewindPreference,
                analogSticksPreference: playback.analogSticksPreference,
                rumblePreference: playback.rumblePreference,
                onQuit: { continuePlaying.endPlayback() }
            )
        }
        .alert(
            "Can't Start Game",
            isPresented: Binding(
                get: { continuePlaying.errorMessage != nil },
                set: { if !$0 { continuePlaying.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(continuePlaying.errorMessage ?? "")
        }
        .redownloadOverlay(
            isPresented: continuePlaying.activeEntry != nil,
            romName: continuePlaying.activeEntry?.rom.name ?? "",
            status: continuePlaying.redownloadStatus,
            failureMessage: continuePlaying.redownloadFailureMessage,
            onCancel: { continuePlaying.cancelRedownload() },
            onDismissFailure: { continuePlaying.dismissRedownloadFailure() }
        )
    }

    private func logOut() {
        session.logOut()
        continuePlaying.clear()
    }

    private func makePairingViewModel() -> TVPairingViewModel {
        let viewModel = TVPairingViewModel(
            deviceAuthService: dependencies.deviceAuthService,
            setupRepository: dependencies.setupRepository,
            heartbeatRepository: dependencies.heartbeatRepository,
            saveSetupConfigurationUseCase: dependencies.saveSetupConfigurationUseCase,
            sharedSignInRepository: dependencies.sharedSignInRepository
        )
        viewModel.onPaired = { session.refresh() }
        return viewModel
    }
}
