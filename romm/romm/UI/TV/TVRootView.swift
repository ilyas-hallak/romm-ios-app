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

    init(dependencies: TVDependencies? = nil) {
        let dependencies = dependencies ?? .shared
        self.dependencies = dependencies
        _session = State(wrappedValue: TVSessionStore(
            setupRepository: dependencies.setupRepository,
            downloadQueueManager: dependencies.downloadQueueManager
        ))
    }

    var body: some View {
        if session.isPaired {
            TVHomeView(
                viewModel: TVHomeViewModel(
                    getPlatformsUseCase: dependencies.makeGetPlatformsUseCase(),
                    platformCores: dependencies.platformCores
                ),
                dependencies: dependencies,
                onLogOut: { session.logOut() }
            )
        } else {
            TVPairingView(viewModel: makePairingViewModel())
        }
    }

    private func makePairingViewModel() -> TVPairingViewModel {
        let viewModel = TVPairingViewModel(
            deviceAuthService: dependencies.deviceAuthService,
            setupRepository: dependencies.setupRepository,
            sharedSignInRepository: dependencies.sharedSignInRepository
        )
        viewModel.onPaired = { session.refresh() }
        return viewModel
    }
}
